import Foundation
import Combine

@MainActor
final class UsageStore: ObservableObject {
    @Published var remote: RemoteUsage?
    @Published var remoteLive = false          // true only if the last fetch succeeded
    @Published var local = LocalUsage()
    @Published var remoteError: String?
    @Published var lastUpdate: Date?
    @Published var isExpanded = false

    private var timer: Timer?
    private var collapseTask: Task<Void, Never>?
    private var scanningLogs = false
    /// Whether the mouse is really over the notch. Set by the window controller; used to ignore spurious hover-exit events.
    var isPointerInside: () -> Bool = { false }

    // Rate limiting: the unofficial usage endpoint is sensitive to repeated calls.
    private let autoInterval: TimeInterval = 600    // automatic/hover refresh: at most once per 10 minutes
    private let manualInterval: TimeInterval = 30   // refresh button: at most once per 30 seconds
    private let maxBackoff: TimeInterval = 7_200    // longest pause after a 429: 2 hours

    private var lastRemoteAttempt: Date
    private var blockedUntil: Date
    private var backoff: TimeInterval
    private let defaults = UserDefaults.standard

    init() {
        lastRemoteAttempt = Date(timeIntervalSince1970: defaults.double(forKey: "lastRemoteAttempt"))
        blockedUntil = Date(timeIntervalSince1970: defaults.double(forKey: "blockedUntil"))
        backoff = defaults.double(forKey: "backoff")

        // The last data successfully loaded from disk, so after a restart it shows "Cache" instead of empty.
        if let data = defaults.data(forKey: "lastRemoteUsage"),
           let saved = try? JSONDecoder().decode(RemoteUsage.self, from: data) {
            remote = saved
        }
        if blockedUntil > Date() { remoteError = rateLimitMessage() }
    }

    func start() {
        // Don't call the server right away when the app is reopened many times (e.g. when rebuilding):
        // use the automatic interval; the last data still shows from cache.
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// The usage endpoint is limited by the interval and backoff. The local logs are only read while a
    /// quota window has no data, the only time their totals are shown.
    func refresh(manual: Bool = false) {
        let now = Date()
        let gap = manual ? manualInterval : autoInterval
        // The file from Claude Code's status line is the main source; the unofficial endpoint is only a fallback.
        let statusline = StatuslineUsageService.load()
        let attempt = statusline == nil && now >= blockedUntil && now.timeIntervalSince(lastRemoteAttempt) >= gap
        if attempt {
            lastRemoteAttempt = now
            defaults.set(now.timeIntervalSince1970, forKey: "lastRemoteAttempt")
        }

        let quota = statusline?.usage ?? remote
        let scan = !scanningLogs && (quota?.fiveHour == nil || quota?.weekly == nil)
        if scan { scanningLogs = true }

        Task.detached(priority: .utility) {
            let localUsage = scan ? LocalUsageService.load() : nil
            var fetched: RemoteUsage?
            var failure: Error?
            if attempt {
                do { fetched = try await RemoteUsageService.fetch() }
                catch { failure = error }
            }
            let result = fetched
            let problem = failure
            await MainActor.run {
                self.apply(local: localUsage, statusline: statusline, attempted: attempt, remote: result, error: problem)
            }
        }
    }

    private func apply(local: LocalUsage?, statusline: StatuslineUsageService.Snapshot?,
                       attempted: Bool, remote: RemoteUsage?, error: Error?) {
        if let local {
            self.local = local
            scanningLogs = false
        }
        lastUpdate = Date()

        if let statusline {
            self.remote = statusline.usage
            remoteLive = Date().timeIntervalSince(statusline.updated) < 1_800   // older than 30 min = Cache
            remoteError = nil
            persist(statusline.usage)
            return
        }

        guard attempted else {
            // Not calling the server this time; update the remaining time if rate limited.
            if blockedUntil > Date() { remoteError = rateLimitMessage() }
            return
        }

        if let remote {
            self.remote = remote
            remoteLive = true
            remoteError = nil
            backoff = 0
            blockedUntil = .distantPast
            persist(remote)
        } else if let error {
            remoteLive = false
            if case RemoteUsageError.rateLimited(let retryAfter) = error {
                backoff = backoff == 0 ? 600 : min(backoff * 2, maxBackoff)
                blockedUntil = Date().addingTimeInterval(max(retryAfter ?? 0, backoff))
                remoteError = rateLimitMessage()
            } else {
                remoteError = error.localizedDescription
            }
        }
        defaults.set(backoff, forKey: "backoff")
        defaults.set(blockedUntil.timeIntervalSince1970, forKey: "blockedUntil")
    }

    private func persist(_ usage: RemoteUsage) {
        if let data = try? JSONEncoder().encode(usage) {
            defaults.set(data, forKey: "lastRemoteUsage")
        }
    }

    private func rateLimitMessage() -> String {
        let minutes = max(1, Int(ceil(blockedUntil.timeIntervalSinceNow / 60)))
        return L10n.t("Dibatasi server (429), coba lagi ±\(minutes) mnt", "Rate limited by server (429), retry in ~\(minutes) min")
    }

    func setHover(_ hovering: Bool) {
        collapseTask?.cancel()
        if hovering {
            if !isExpanded { refresh() }   // still limited by the 5-minute interval
            isExpanded = true
        } else {
            // A small delay so it doesn't flicker when the cursor passes over the edge.
            collapseTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                // SwiftUI sometimes reports a hover exit when the window is resized under a still cursor.
                // If the pointer is still over the notch, stay expanded; a real exit will arrive later.
                if !Task.isCancelled, let self, !self.isPointerInside() { self.isExpanded = false }
            }
        }
    }
}
