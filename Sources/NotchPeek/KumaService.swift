import Foundation
import Combine

/// A monitor on an Uptime Kuma status page.
struct ServiceStatus: Equatable, Identifiable {
    /// Kuma heartbeat status codes.
    enum State: Int { case down = 0, up = 1, pending = 2, maintenance = 3 }

    struct Beat: Equatable {
        let state: State
        let time: Date
        let ping: Int?          // milliseconds
    }

    let id: Int
    let name: String
    let beats: [Beat]           // oldest first, at most 50
    let uptime: Double?         // 0...1 over 24 hours

    var state: State? { beats.last?.state }

    /// "100%" / "99.9%". Rounds down, so 99.96 % doesn't read as 100 %.
    var uptimeText: String {
        guard let uptime else { return "—" }
        let percent = (uptime * 1000).rounded(.down) / 10
        return percent >= 100 ? "100%" : String(format: "%.1f%%", percent)
    }

    /// When the current outage began: the first "down" since the last "up".
    var downSince: Date? {
        let sinceUp = beats.reversed().prefix { $0.state != .up }
        return sinceUp.last { $0.state == .down }?.time
    }
}

/// Reads a status page through Kuma's public status-page API (no login needed).
enum KumaAPI {
    struct Page: Equatable {
        let base: URL           // "http://localhost:3006"
        let slug: String

        /// The port to forward over SSH: only for an address on this Mac that names one.
        var tunnelPort: Int? {
            ["localhost", "127.0.0.1"].contains(base.host ?? "") ? base.port : nil
        }
    }

    enum Failure: Error { case unreachable, notFound }

    /// Accepts the address shown in the browser, e.g. "http://localhost:3006/status/notch".
    static func parse(_ text: String) -> Page? {
        guard var comps = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(comps.scheme?.lowercased() ?? ""), comps.host?.isEmpty == false else { return nil }
        var path = comps.path.split(separator: "/").map(String.init)
        guard path.count >= 2, path[path.count - 2] == "status" else { return nil }
        let slug = path.removeLast()
        path.removeLast()
        comps.path = path.isEmpty ? "" : "/" + path.joined(separator: "/")
        comps.query = nil
        comps.fragment = nil
        return comps.url.map { Page(base: $0, slug: slug) }
    }

    static func services(_ page: Page) async throws -> [ServiceStatus] {
        let config: ConfigReply = try await get(page.base.appendingPathComponent("api/status-page/\(page.slug)"))
        let live: HeartbeatReply = try await get(page.base.appendingPathComponent("api/status-page/heartbeat/\(page.slug)"))

        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.timeZone = TimeZone(identifier: "UTC")
        time.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        return config.publicGroupList.flatMap(\.monitorList).map { monitor in
            let beats = (live.heartbeatList["\(monitor.id)"] ?? []).compactMap { raw -> ServiceStatus.Beat? in
                guard let state = ServiceStatus.State(rawValue: raw.status), let date = time.date(from: raw.time) else { return nil }
                return ServiceStatus.Beat(state: state, time: date, ping: raw.ping.map { Int($0.rounded()) })
            }
            return ServiceStatus(id: monitor.id, name: monitor.name, beats: beats, uptime: live.uptimeList["\(monitor.id)_24"])
        }
    }

    private static func get<Reply: Decodable>(_ url: URL) async throws -> Reply {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { throw Failure.unreachable }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw Failure.notFound }
        return reply
    }

    private struct ConfigReply: Decodable {
        struct Group: Decodable { let monitorList: [Monitor] }
        struct Monitor: Decodable { let id: Int; let name: String }
        let publicGroupList: [Group]
    }

    private struct HeartbeatReply: Decodable {
        struct Beat: Decodable { let status: Int; let time: String; let ping: Double? }
        let heartbeatList: [String: [Beat]]
        let uptimeList: [String: Double]
    }
}

/// Polls the status page set in Settings every 30 s and posts a notice when a service goes down or comes back.
@MainActor
final class KumaStore: ObservableObject {
    enum Phase { case loading, needsURL, unreachable, notFound, ready }

    @Published private(set) var phase: Phase = .loading
    /// Down services first, otherwise in the status page's order.
    @Published private(set) var services: [ServiceStatus] = []
    var onNotice: ((NoticeInfo) -> Void)?
    /// Opened when an SSH destination is set, so a Kuma on a server's localhost is reachable.
    let tunnel = SSHTunnel()

    private let settings: SettingsStore
    private var loop: Task<Void, Never>?
    private var observer: AnyCancellable?
    private var tunnelObserver: AnyCancellable?
    /// Services already reported down (id → since when), so each outage is announced once.
    private var down: [Int: Date] = [:]

    init(settings: SettingsStore) { self.settings = settings }

    func start() {
        observer = settings.$kumaURL.dropFirst().removeDuplicates().sink { [weak self] _ in
            // `$kumaURL` fires before the value is stored, so restart on the next turn.
            Task { @MainActor in
                self?.down = [:]
                self?.services = []
                self?.phase = .loading
                self?.restart()
            }
        }
        tunnel.onConnected = { [weak self] in Task { await self?.poll() } }   // don't wait 30 s
        tunnelObserver = settings.$sshTarget.combineLatest(settings.$kumaURL)
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] target, url in
                self?.tunnel.configure(target: target, port: KumaAPI.parse(url)?.tunnelPort)
            }
        restart()
    }

    private func restart() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard await self?.poll() != nil else { return }
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    func poll() async {
        guard let page = KumaAPI.parse(settings.kumaURL) else {
            phase = .needsURL
            services = []
            return
        }
        do {
            let fresh = try await KumaAPI.services(page)
            guard !Task.isCancelled else { return }
            apply(fresh)
        } catch {
            guard !Task.isCancelled else { return }
            // Old values would look current, so drop them. `down` is kept: no repeat notice after a reconnect.
            services = []
            phase = (error as? KumaAPI.Failure) == .notFound ? .notFound : .unreachable
        }
    }

    private func apply(_ fresh: [ServiceStatus]) {
        var wentDown: [ServiceStatus] = []
        var recovered: [(service: ServiceStatus, duration: TimeInterval)] = []
        for service in fresh {
            if service.state == .down, down[service.id] == nil {
                down[service.id] = service.downSince ?? Date()
                wentDown.append(service)
            } else if service.state == .up, let since = down.removeValue(forKey: service.id) {
                let back = service.beats.first { $0.state == .up && $0.time > since }?.time ?? Date()
                recovered.append((service, back.timeIntervalSince(since)))
            }
        }

        let sorted = fresh.filter { $0.state == .down } + fresh.filter { $0.state != .down }
        if services != sorted { services = sorted }
        phase = .ready

        if !wentDown.isEmpty {
            let since = wentDown.compactMap { down[$0.id] }.min() ?? Date()
            onNotice?(.servicesDown(wentDown, since: since))
        }
        if !recovered.isEmpty {
            onNotice?(.servicesUp(recovered.map(\.service), downFor: recovered.map(\.duration).max() ?? 0))
        }
    }
}

extension NoticeInfo {
    static func servicesDown(_ services: [ServiceStatus], since: Date) -> NoticeInfo {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = L10n.t("HH.mm", "HH:mm")
        let one = services.count == 1 ? services.first : nil
        return NoticeInfo(style: .serviceDown,
                          title: one.map { "\($0.name) down" }
                              ?? L10n.t("\(services.count) layanan down", "\(services.count) services down"),
                          subtitle: "Uptime Kuma",
                          detail: one.map { L10n.t("Uptime 24 jam: \($0.uptimeText)", "24h uptime: \($0.uptimeText)") }
                              ?? services.map(\.name).joined(separator: ", "),
                          value: time.string(from: since),
                          valueCaption: L10n.t("sejak", "since"))
    }

    static func servicesUp(_ services: [ServiceStatus], downFor: TimeInterval) -> NoticeInfo {
        let one = services.count == 1 ? services.first : nil
        return NoticeInfo(style: .serviceUp,
                          title: one.map { L10n.t("\($0.name) pulih", "\($0.name) is back up") }
                              ?? L10n.t("\(services.count) layanan pulih", "\(services.count) services back up"),
                          subtitle: "Uptime Kuma",
                          detail: one.map { L10n.t("Uptime 24 jam: \($0.uptimeText)", "24h uptime: \($0.uptimeText)") }
                              ?? services.map(\.name).joined(separator: ", "),
                          value: shortDuration(downFor),
                          valueCaption: L10n.t("sempat down", "was down"))
    }
}
