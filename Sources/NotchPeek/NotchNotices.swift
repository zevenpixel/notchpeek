import SwiftUI

/// Content of a generic notification toast (prayer time, workflow finished). Shown through the same toast queue as Claude's.
struct NoticeInfo: Equatable {
    enum Style { case prayer, workflowSuccess, workflowFailed }

    let style: Style
    let title: String
    let subtitle: String
    let detail: String
    let badge: String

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

    // MARK: Samples (the prayer and workflow data are still mockups)

    static var prayerSample: NoticeInfo {
        NoticeInfo(style: .prayer,
                   title: L10n.t("Waktu Ashar", "Time for Asr"),
                   subtitle: L10n.t("Jakarta · 15.16", "Jakarta · 15:16"),
                   detail: L10n.t("Saatnya menunaikan salat Ashar.", "It's time for the Asr prayer."),
                   badge: L10n.t("Masuk", "Now"))
    }

    static var workflowSuccessSample: NoticeInfo {
        NoticeInfo(style: .workflowSuccess,
                   title: L10n.t("Workflow selesai", "Workflow finished"),
                   subtitle: "NotchPeek · main · #482",
                   detail: L10n.t("CI · build lulus dalam 2m 31d", "CI · build passed in 2m 31s"),
                   badge: L10n.t("Sukses", "Passed"))
    }

    static var workflowFailedSample: NoticeInfo {
        NoticeInfo(style: .workflowFailed,
                   title: L10n.t("Workflow gagal", "Workflow failed"),
                   subtitle: "lumi · fix/login · #97",
                   detail: L10n.t("CI · test gagal di langkah Run tests", "CI · test failed at step Run tests"),
                   badge: L10n.t("Gagal", "Failed"))
    }
}

/// Notification card below the notch for a `NoticeInfo`. Same look as `ClaudeToastView`.
struct NoticeToastView: View {
    let notice: NoticeInfo
    let notchHeight: CGFloat
    let onClose: () -> Void

    var body: some View {
        let color = notice.color
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8.4, style: .continuous).fill(color.opacity(0.22))
                        Image(systemName: notice.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(color)
                    }
                    .frame(width: 28, height: 28)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(notice.title).font(.system(size: 12, weight: .semibold))
                        Text(notice.subtitle)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 4)
                    Text(notice.badge)
                        .font(.system(size: 8.5, weight: .heavy))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(color.opacity(0.2)))
                        .foregroundStyle(color)
                }

                Text(notice.detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)

                HStack(spacing: 7) {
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
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.16), color.opacity(0.05)],
                                         startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(color.opacity(0.35), lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
    }
}
