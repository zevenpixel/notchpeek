import SwiftUI

enum ClaudePalette {
    static let working = Color(red: 0.35, green: 0.75, blue: 1.00)
    static let done    = Color(red: 0.30, green: 0.90, blue: 0.60)
    static let waiting = Color(red: 1.00, green: 0.71, blue: 0.28)

    static func color(_ state: ClaudeSession.State) -> Color {
        switch state {
        case .working: return working
        case .done:    return done
        case .waiting: return waiting
        }
    }
}

/// A rotating arc. Its angle is computed from time (no @State) so no animation "leaks".
struct ClaudeSpinner: View {
    var color: Color
    var size: CGFloat = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let angle = ctx.date.spinFraction * 360
            ZStack {
                Circle().stroke(color.opacity(0.25), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: size, height: size)
        }
    }
}

private extension Date {
    /// Fraction of a second (0..<1), one rotation per second.
    var spinFraction: Double {
        timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
    }
}

/// Status icon box (spinner / checkmark / bell).
struct ClaudeStateIcon: View {
    let state: ClaudeSession.State
    var size: CGFloat = 20

    var body: some View {
        let color = ClaudePalette.color(state)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(color.opacity(0.22))
            switch state {
            case .working:
                ClaudeSpinner(color: color, size: size * 0.55)
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(color)
            case .waiting:
                Image(systemName: "bell.fill")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Left side of the (collapsed) notch: Claude Code status.
struct ClaudeChip: View {
    let chip: ClaudeChipState

    var body: some View {
        switch chip {
        case .working(let s):
            HStack(spacing: 7) {
                ClaudeStateIcon(state: .working)
                label(s.toolLabel, ClaudePalette.working)
            }
        case .done:
            HStack(spacing: 7) {
                ClaudeStateIcon(state: .done)
                label(L10n.t("Selesai", "Done"), ClaudePalette.done)
            }
        case .waiting:
            HStack(spacing: 7) {
                ClaudeStateIcon(state: .waiting)
                label(L10n.t("Butuh izin", "Needs approval"), ClaudePalette.waiting)
            }
        }
    }

    private func label(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .foregroundStyle(color)
    }
}

/// Notification card that appears below the notch: task done or approval needed.
struct ClaudeToastView: View {
    let toast: ClaudeToast
    let notchHeight: CGFloat
    let onOpen: () -> Void
    let onClose: () -> Void

    private var kindState: ClaudeSession.State { toast.kind == .done ? .done : .waiting }
    private var color: Color { ClaudePalette.color(kindState) }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    ClaudeStateIcon(state: kindState, size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(toast.kind == .done ? L10n.t("Claude Code selesai", "Claude Code finished") : L10n.t("Claude butuh persetujuan", "Claude needs approval"))
                            .font(.system(size: 12, weight: .semibold))
                        subtitle
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 4)
                    Text(toast.kind == .done ? L10n.t("Selesai", "Done") : L10n.t("Menunggu", "Waiting"))
                        .font(.system(size: 8.5, weight: .heavy))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(color.opacity(0.2)))
                        .foregroundStyle(color)
                }

                if !toast.session.message.isEmpty {
                    Text(displayMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 7) {
                    Button(action: onOpen) {
                        Text(L10n.t("Buka terminal", "Open terminal"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.85))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(color))
                    }
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Text(toast.kind == .done ? L10n.t("Tutup", "Dismiss") : L10n.t("Nanti", "Later"))
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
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

    @ViewBuilder
    private var subtitle: some View {
        if toast.kind == .done {
            Text("\(toast.session.project) · \(claudeDuration(toast.session.duration))")
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text("\(toast.session.project) · \(L10n.t("menunggu", "waiting")) \(claudeDuration(ctx.date.timeIntervalSince(toast.session.updated)))")
            }
        }
    }

    /// Claude Code's permission message is in English: "Claude needs your permission to use Bash".
    private var displayMessage: String {
        let m = toast.session.message
        let prefix = "Claude needs your permission to use "
        if toast.kind == .waiting, m.hasPrefix(prefix) {
            return L10n.t("Izin untuk menjalankan: ", "Permission to run: ") + String(m.dropFirst(prefix.count))
        }
        return m
    }
}
