import SwiftUI

/// Content of a generic notification toast (prayer time, workflow finished). Shown through the same toast queue as Claude's.
struct NoticeInfo: Equatable {
    enum Style { case prayer, workflowSuccess, workflowFailed }

    let style: Style
    let title: String
    let subtitle: String
    let detail: String
    /// Big figure on the right (prayer time, workflow duration) and its small caption.
    let value: String
    let valueCaption: String

    /// Identifies the notification type; a newer one of the same type replaces the older.
    var key: String { style == .prayer ? "prayer" : "workflow" }
    var sound: SoundCenter.Kind { style == .prayer ? .prayer : .workflow }

    var color: Color {
        switch style {
        case .prayer:          return Color(red: 0.35, green: 0.95, blue: 0.80)
        case .workflowSuccess: return ClaudePalette.done
        case .workflowFailed:  return Color(red: 1.00, green: 0.35, blue: 0.40)
        }
    }

    var icon: String {
        switch style {
        case .prayer:          return "moon.stars.fill"
        case .workflowSuccess: return "checkmark"
        case .workflowFailed:  return "xmark"
        }
    }

    /// Large faint symbol behind the card.
    var watermark: String {
        switch style {
        case .prayer:          return "moon.stars.fill"
        case .workflowSuccess: return "checkmark.seal.fill"
        case .workflowFailed:  return "exclamationmark.octagon.fill"
        }
    }

    var detailIcon: String {
        switch style {
        case .prayer:          return "clock"
        case .workflowSuccess: return "arrow.triangle.branch"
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
            .background(
                ZStack(alignment: .topTrailing) {
                    LinearGradient(colors: [color.opacity(0.16), color.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: notice.watermark)
                        .font(.system(size: 64))
                        .foregroundStyle(color.opacity(0.05))
                        .offset(x: 10, y: -6)
                }
            )
            .overlay(alignment: .bottom) { countdownBar(color) }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(color.opacity(0.35), lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
    }

    // MARK: Pieces

    /// Icon box with a soft ring that pulses outward about once every two seconds.
    private func icon(_ color: Color) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(color.opacity((1 - phase) * 0.5), lineWidth: 1.5)
                    .scaleEffect(1 + 0.45 * phase)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.34), color.opacity(0.14)], startPoint: .top, endPoint: .bottom))
                Image(systemName: notice.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
            }
            .frame(width: 34, height: 34)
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
