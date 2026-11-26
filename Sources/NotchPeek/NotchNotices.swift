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

    var icon: String {
        switch style {
        case .prayer:          return "moon.stars.fill"
        case .workflowSuccess: return "checkmark"
        case .serviceUp:       return "arrow.up"
        case .serviceDown:     return "arrow.down"
        case .workflowFailed:  return "xmark"
        }
    }

    /// Large faint symbol behind the card; nil for prayer, which has its own star pattern.
    var watermark: String? {
        switch style {
        case .prayer:          return nil
        case .workflowSuccess: return "checkmark.seal.fill"
        case .serviceUp, .serviceDown: return "waveform.path.ecg"
        case .workflowFailed:  return "exclamationmark.octagon.fill"
        }
    }

    var detailIcon: String {
        switch style {
        case .prayer:          return "clock"
        case .workflowSuccess: return "arrow.triangle.branch"
        case .serviceUp, .serviceDown: return "waveform.path.ecg"
        case .workflowFailed:  return "exclamationmark.triangle.fill"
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

/// Notification card below the notch for a `NoticeInfo`. Same frame as `ClaudeToastView`, with a countdown bar along the bottom edge.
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

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    icon(color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Text(notice.subtitle)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(notice.value)
                            .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(color)
                        Text(notice.valueCaption.uppercased())
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(0.6)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: notice.detailIcon)
                        .font(.system(size: 9))
                        .foregroundStyle(color)
                    Text(notice.detail).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.8))
                .padding(.vertical, 5)

                HStack(spacing: 8) {
                    Button(action: onClose) {
                        Text(L10n.t("Tutup", "Dismiss"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.85))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(color))
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)
                    countdownLabel
                }
            }
            .padding(12)
            .background(background(color))
            .overlay(alignment: .bottom) { countdownBar(color) }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(color.opacity(notice.style == .prayer ? 0.55 : 0.35), lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
    }

    // MARK: Pieces

    /// Workflow: a faint watermark. Prayer: emerald with an eight-point star pattern that fades out to the left.
    @ViewBuilder
    private func background(_ color: Color) -> some View {
        if let watermark = notice.watermark {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [color.opacity(0.16), color.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                Image(systemName: watermark)
                    .font(.system(size: 64))
                    .foregroundStyle(color.opacity(0.05))
                    .offset(x: 10, y: -6)
            }
        } else {
            PrayerBackground(patternOpacity: 0.22)
        }
    }

    /// Icon box (a mihrab arch for prayer) with a soft ring that pulses outward about once every two seconds.
    private func icon(_ color: Color) -> some View {
        let prayer = notice.style == .prayer
        let shape = prayer ? AnyShape(MihrabArch()) : AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        return TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2
            ZStack {
                shape
                    .stroke(color.opacity((1 - phase) * 0.5), lineWidth: 1.5)
                    .scaleEffect(1 + 0.45 * phase)
                shape
                    .fill(LinearGradient(colors: [color.opacity(prayer ? 0.14 : 0.34), color.opacity(0.14)], startPoint: .top, endPoint: .bottom))
                if prayer {
                    shape.stroke(color, lineWidth: 1.2)
                }
                Image(systemName: notice.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                    .offset(y: prayer ? 3 : 0)   // sits below the arch's point
            }
            .frame(width: 34, height: prayer ? 38 : 34)
        }
    }

    /// "Closing in 6 s", or "Paused" while the countdown is held.
    private var countdownLabel: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            HStack(spacing: 4) {
                Image(systemName: timer == nil ? "pause.fill" : "timer").font(.system(size: 8))
                if let timer {
                    let left = max(0, Int(ceil(timer.end.timeIntervalSince(ctx.date))))
                    Text(L10n.t("Menutup dalam \(left) dtk", "Closing in \(left)s"))
                } else {
                    Text(L10n.t("Ditahan", "Paused"))
                }
            }
            .font(.system(size: 9, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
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
                    .fill(LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing))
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
private struct MihrabArch: Shape {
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
private struct EightPointStars: Shape {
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
