import SwiftUI

/// Status tab: the monitors on the Uptime Kuma status page set in Settings.
struct StatusView: View {
    @ObservedObject var store: KumaStore
    @ObservedObject private var tunnel: SSHTunnel
    private let onOpenSettings: () -> Void

    init(store: KumaStore, onOpenSettings: @escaping () -> Void = {}) {
        self.store = store
        tunnel = store.tunnel
        self.onOpenSettings = onOpenSettings
    }

    private let amber = ClaudePalette.waiting
    private let red = Color(red: 1.00, green: 0.35, blue: 0.40)
    private let green = ClaudePalette.done
    private let blue = ClaudePalette.working
    private let barCount = 24
    // Five whole rows fit under the header inside the card; more are reached by scrolling.
    private let rowHeight: CGFloat = 23
    private let rowSpacing: CGFloat = 3
    private let visibleRows = 5

    var body: some View {
        TabCard {
            switch store.phase {
            case .loading:
                TabEmptyState(symbol: "arrow.triangle.2.circlepath", tint: blue,
                              title: L10n.t("Memuat status…", "Loading status…"), text: "Uptime Kuma")
            case .needsURL:
                setup
            case .unreachable:
                unreachable
            case .notFound:
                TabEmptyState(symbol: "questionmark.circle", tint: amber,
                              title: L10n.t("Status page tidak ditemukan", "Status page not found"),
                              text: L10n.t("Cek URL status page di Pengaturan.", "Check the status page URL in Settings."))
            case .ready:
                if store.services.isEmpty {
                    TabEmptyState(symbol: "waveform.path.ecg", tint: blue,
                                  title: L10n.t("Belum ada monitor", "No monitors yet"),
                                  text: L10n.t("Tambahkan monitor ke status page di Kuma.", "Add monitors to the status page in Kuma."))
                } else {
                    list
                }
            }
        }
    }

    /// Says what the app's own tunnel is doing, when it runs one.
    @ViewBuilder private var unreachable: some View {
        switch tunnel.state {
        case .connecting:
            TabEmptyState(symbol: "arrow.triangle.2.circlepath", tint: blue,
                          title: L10n.t("Menyambungkan SSH tunnel…", "Opening the SSH tunnel…"),
                          text: L10n.t("Status muncul begitu tersambung.", "Status appears once connected."))
        case .failed(let reason):
            TabEmptyState(symbol: "bolt.horizontal.circle", tint: amber,
                          title: L10n.t("SSH tunnel gagal", "SSH tunnel failed"), text: reason)
        case .off, .connected:
            TabEmptyState(symbol: "bolt.horizontal.circle", tint: amber,
                          title: L10n.t("Uptime Kuma tidak terjangkau", "Uptime Kuma is unreachable"),
                          text: tunnel.state == .connected
                              ? L10n.t("Tunnel tersambung, tapi Kuma tidak menjawab.", "The tunnel is up, but Kuma isn't answering.")
                              : L10n.t("Pastikan SSH tunnel ke server aktif.", "Check that the SSH tunnel to the server is up."))
        }
    }

    private var setup: some View {
        VStack(spacing: 0) {
            TabEmptyState(symbol: "waveform.path.ecg", tint: blue,
                          title: L10n.t("Status layanan belum diatur", "Service status isn't set up"),
                          text: L10n.t("Isi URL status page Kuma di Pengaturan.", "Enter your Kuma status page URL in Settings."))
            Button(action: onOpenSettings) {
                Text(L10n.t("Buka Pengaturan", "Open Settings"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(blue))
            }
            .buttonStyle(.plain)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            ScrollView(showsIndicators: false) {
                VStack(spacing: rowSpacing) {
                    ForEach(store.services) { row($0) }
                }
            }
            .frame(height: CGFloat(visibleRows) * rowHeight + CGFloat(visibleRows - 1) * rowSpacing)
        }
    }

    private var header: some View {
        let down = store.services.filter { $0.state == .down }.count
        let other = store.services.filter { $0.state != .up }.count - down
        let color = down > 0 ? red : other > 0 ? amber : green
        let verdict = down > 0 ? "\(down) down"
            : other > 0 ? L10n.t("\(other) belum normal", "\(other) not up")
            : L10n.t("Semua normal", "All up")
        return HStack(spacing: 5) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 9))
            Text("Uptime Kuma").font(.system(size: 9.5, weight: .bold))
            Text("· " + L10n.t("\(store.services.count) layanan", "\(store.services.count) services"))
                .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
            Spacer()
            Circle().fill(color).frame(width: 6, height: 6)
            Text(verdict).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(color)
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    private func color(_ state: ServiceStatus.State?) -> Color {
        switch state {
        case .up:          return green
        case .down:        return red
        case .pending:     return amber
        case .maintenance: return blue
        case nil:          return .white.opacity(0.25)
        }
    }

    private func detail(_ service: ServiceStatus) -> String {
        switch service.state {
        case .up:
            // Push monitors report a job's duration here, which can be many seconds.
            return service.beats.last?.ping.map { $0 < 10_000 ? "\($0) ms" : "\($0 / 1000) s" } ?? "—"
        case .down:        return "down"
        case .pending:     return "pending"
        case .maintenance: return "maint."
        case nil:          return "—"
        }
    }

    private func row(_ service: ServiceStatus) -> some View {
        let isDown = service.state == .down
        let beats = Array(service.beats.suffix(barCount))
        return HStack(spacing: 8) {
            Circle().fill(color(service.state)).frame(width: 7, height: 7)
            Text(service.name)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
                .frame(width: 112, alignment: .leading)
                .help(service.name)
            HStack(spacing: 2) {
                ForEach(0..<barCount, id: \.self) { i in
                    let beat = i - (barCount - beats.count)     // newest on the right
                    Capsule()
                        .fill(beat < 0 ? Color.white.opacity(0.1) : color(beats[beat].state).opacity(beats[beat].state == .up ? 0.7 : 1))
                        .frame(width: 3, height: 12)
                }
            }
            Text(detail(service))
                .font(.system(size: 9.5).monospacedDigit())
                .lineLimit(1)
                .foregroundStyle(isDown ? red : .white.opacity(0.55))
                .frame(width: 44, alignment: .leading)
            Spacer(minLength: 0)
            Text(service.uptimeText)
                .font(.system(size: 10, weight: .bold).monospacedDigit())
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .frame(height: rowHeight)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isDown ? red.opacity(0.14) : Color.white.opacity(0.05)))
    }
}
