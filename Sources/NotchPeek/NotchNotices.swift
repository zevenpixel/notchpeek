import SwiftUI

/// Content of a generic notification toast (prayer time, workflow finished). Shown through the same toast queue as Claude's.
struct NoticeInfo: Equatable {
    enum Style { case prayer, workflowSuccess, workflowFailed, serviceDown, serviceUp }

    let style: Style
    let title: String
    let subtitle: String
    let detail: String
    /// Big figure on the right (prayer time, workflow duration) and its small caption.
    let value: String
    let valueCaption: String

    /// Identifies the notification type; a newer one of the same type replaces the older.
    var key: String {
        switch style {
        case .prayer:                          return "prayer"
        case .workflowSuccess, .workflowFailed: return "workflow"
        case .serviceDown:                     return "service-down"
        case .serviceUp:                       return "service-up"
        }
    }
    var sound: SoundCenter.Kind {
        switch style {
        case .prayer:                          return .prayer
        case .workflowSuccess, .workflowFailed: return .workflow
        case .serviceDown, .serviceUp:         return .service
        }
    }

    var color: Color {
        switch style {
        case .prayer:          return PrayerBackground.gold
        case .workflowSuccess, .serviceUp: return ClaudePalette.done
        case .workflowFailed, .serviceDown: return Color(red: 1.00, green: 0.35, blue: 0.40)
        }
    }

    var reaction: MascotReaction {
        switch style {
        case .prayer:          return .prayer
        case .workflowSuccess: return .passed
        case .workflowFailed:  return .failed
        case .serviceDown:     return .down
        case .serviceUp:       return .recovered
        }
    }

    /// Small heading above the title: the status plus the big figure.
    var kicker: String {
        switch style {
        case .prayer:          return L10n.t("Waktu salat", "Prayer time") + " · " + value
        case .workflowSuccess: return L10n.t("Lulus", "Passed") + " · " + value
        case .workflowFailed:  return L10n.t("Gagal", "Failed") + " · " + value
        case .serviceDown:     return "Down · \(valueCaption) \(value)"
        case .serviceUp:       return L10n.t("Pulih", "Recovered") + " · \(valueCaption) \(value)"
        }
    }

    // MARK: Samples (for the test buttons; real notices are built by PrayerStore and WorkflowStore)

    static var prayerSample: NoticeInfo {
        let city = UserDefaults.standard.string(forKey: SettingsStore.cityKey) ?? "Jakarta"
        return NoticeInfo(style: .prayer,
                          title: L10n.t("Waktu Ashar", "Time for Asr"),
                          subtitle: city,
                          detail: L10n.t("Berikutnya Maghrib 17.58 · 2j 42m lagi", "Next: Maghrib 17:58 · in 2h 42m"),
                          value: L10n.t("15.16", "15:16"),
                          valueCaption: "WIB")
    }

    static var serviceDownSample: NoticeInfo {
        NoticeInfo(style: .serviceDown, title: L10n.t("Website down", "Website down"), subtitle: "Uptime Kuma",
                   detail: L10n.t("Uptime 24 jam: 97.4%", "24h uptime: 97.4%"),
                   value: L10n.t("14.32", "14:32"), valueCaption: L10n.t("sejak", "since"))
    }

    static var serviceUpSample: NoticeInfo {
        NoticeInfo(style: .serviceUp, title: L10n.t("Website pulih", "Website is back up"), subtitle: "Uptime Kuma",
                   detail: L10n.t("Uptime 24 jam: 97.4%", "24h uptime: 97.4%"),
                   value: "6m", valueCaption: L10n.t("sempat down", "was down"))
    }

    static var workflowSuccessSample: NoticeInfo {
        NoticeInfo(style: .workflowSuccess,
                   title: L10n.t("CI · build lulus", "CI · build passed"),
                   subtitle: "NotchPeek · main · #482",
                   detail: L10n.t("feat: add notch tabs · 5/5 langkah", "feat: add notch tabs · 5/5 steps"),
                   value: L10n.t("2m 31d", "2m 31s"),
                   valueCaption: L10n.t("durasi", "duration"))
    }

    static var workflowFailedSample: NoticeInfo {
        NoticeInfo(style: .workflowFailed,
                   title: L10n.t("CI · test gagal", "CI · test failed"),
                   subtitle: "lumi · fix/login · #97",
                   detail: L10n.t("Gagal di langkah 3/5: Run tests", "Failed at step 3/5: Run tests"),
                   value: L10n.t("1m 08d", "1m 08s"),
                   valueCaption: L10n.t("durasi", "duration"))
    }
}

/// Notification card below the notch for a `NoticeInfo`. Same layout as `ClaudeToastView`, with a countdown bar along the bottom edge.
struct NoticeToastView: View {
    let notice: NoticeInfo
    /// The running auto-dismiss countdown; nil while it is paused (notch open, or pointer over the toast).
    let timer: ToastTimer?
    let notchHeight: CGFloat
    let onClose: () -> Void

    var body: some View {
        let color = notice.color
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)

            VStack(alignment: .leading, spacing: 0) {
                AlertHeading(kicker: notice.kicker, color: color, title: notice.title)
                Text(subtitle)
                    .alertSubtitle()
                Text(notice.detail)
                    .alertDetail()
                    .lineLimit(1)
                    .padding(.top, 8)
                Spacer(minLength: 6)
                Button(action: onClose) {
                    Text(L10n.t("Tutup", "Dismiss")).alertButton(color)
                }
                .buttonStyle(.plain)
            }
            .alertContent()
        }
        .background(AlertBackdrop(reaction: notice.reaction, color: color, notchHeight: notchHeight))
        .overlay(alignment: .bottom) { countdownBar(color) }
    }

    /// The prayer card's time zone moves next to the city.
    private var subtitle: String {
        notice.style == .prayer && !notice.valueCaption.isEmpty ? "\(notice.subtitle) · \(notice.valueCaption)" : notice.subtitle
    }

    /// A bar along the bottom edge that shrinks to nothing when the toast closes; full while paused.
    private func countdownBar(_ color: Color) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let progress: Double = {
                guard let timer else { return 1 }
                return min(1, max(0, timer.end.timeIntervalSince(ctx.date) / timer.duration))
            }()
            GeometryReader { g in
                Rectangle()
                    .fill(LinearGradient(colors: [color.opacity(0), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * progress)
                    .opacity(timer == nil ? 0.35 : 1)
            }
        }
        .frame(height: 3)
    }
}

/// Prayer theme (toast and Prayer Time tab): emerald with an eight-point star pattern that fades out to the left.
struct PrayerBackground: View {
    static let gold = Color(red: 0.91, green: 0.77, blue: 0.41)
    static let emerald = Color(red: 0.03, green: 0.18, blue: 0.13)

    let patternOpacity: Double

    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Color(red: 0.06, green: 0.30, blue: 0.22), location: 0),
                                   .init(color: Color(red: 0.03, green: 0.16, blue: 0.12), location: 0.7),
                                   .init(color: Color(red: 0.02, green: 0.13, blue: 0.10), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            EightPointStars()
                .stroke(Self.gold.opacity(patternOpacity), lineWidth: 0.8)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .black, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
        }
    }
}

/// Pointed arch like a mosque's prayer niche.
struct MihrabArch: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(0, 1))
        path.addLine(to: point(0, 0.45))
        path.addCurve(to: point(0.5, 0), control1: point(0, 0.22), control2: point(0.3, 0.17))
        path.addCurve(to: point(1, 0.45), control1: point(0.7, 0.17), control2: point(1, 0.22))
        path.addLine(to: point(1, 1))
        path.closeSubpath()
        return path
    }
}

/// Eight-point stars tiled over the whole rect, joined to each other at their horizontal and vertical points.
struct EightPointStars: Shape {
    func path(in rect: CGRect) -> Path {
        let tile: CGFloat = 32, outer: CGFloat = 14, inner: CGFloat = 8
        var path = Path()
        for x in stride(from: rect.minX, to: rect.maxX, by: tile) {
            for y in stride(from: rect.minY, to: rect.maxY, by: tile) {
                let center = CGPoint(x: x + tile / 2, y: y + tile / 2)
                path.addLines((0..<16).map { i in
                    let radius = i.isMultiple(of: 2) ? outer : inner
                    let angle = CGFloat(i) * .pi / 8
                    return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                })
                path.closeSubpath()
                for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                    path.move(to: CGPoint(x: center.x + dx * outer, y: center.y + dy * outer))
                    path.addLine(to: CGPoint(x: center.x + dx * tile / 2, y: center.y + dy * tile / 2))
                }
            }
        }
        return path
    }
}
