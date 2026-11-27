import SwiftUI
import AppKit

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

/// A rotating arc, turned by Core Animation: the render server does the spinning, so the app does not redraw per frame.
struct ClaudeSpinner: View {
    var color: Color
    var size: CGFloat = 12

    var body: some View {
        SpinnerLayer(color: NSColor(color))
            .frame(width: size + 2, height: size + 2)   // half the line width lies outside the circle
            .padding(-1)
    }
}

private struct SpinnerLayer: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> SpinnerNSView { SpinnerNSView() }
    func updateNSView(_ view: SpinnerNSView, context: Context) { view.color = color }
}

private final class SpinnerNSView: NSView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()

    var color: NSColor = .white {
        didSet {
            track.strokeColor = color.withAlphaComponent(0.25).cgColor
            arc.strokeColor = color.cgColor
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for shape in [track, arc] {
            shape.fillColor = nil
            shape.lineWidth = 2
            layer?.addSublayer(shape)
        }
        arc.lineCap = .round
        arc.strokeEnd = 0.28
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        for shape in [track, arc] {
            shape.frame = bounds
            shape.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
            shape.contentsScale = scale
        }
    }

    // Core Animation drops animations when the view leaves its window, so it is added each time it joins one.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi   // clockwise
        spin.duration = 1
        spin.repeatCount = .greatestFiniteMagnitude
        spin.isRemovedOnCompletion = false
        // Without a cap the render server composites at the display's full rate, which cost more than it saved.
        spin.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        arc.add(spin, forKey: "spin")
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
                label(L10n.t("Izin", "Approval"), ClaudePalette.waiting)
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
        let done = toast.kind == .done
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)

            VStack(alignment: .leading, spacing: 0) {
                AlertHeading(kicker: done ? L10n.t("Selesai", "Done") : L10n.t("Butuh izin", "Needs approval"),
                             color: color,
                             title: done ? L10n.t("Claude Code selesai", "Claude Code finished") : L10n.t("Claude butuh persetujuan", "Claude needs approval"))
                subtitle
                    .alertSubtitle()

                if !toast.session.message.isEmpty {
                    Text(displayMessage)
                        .alertDetail()
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }

                Spacer(minLength: 6)

                HStack(spacing: 7) {
                    Button(action: onOpen) {
                        Text(L10n.t("Buka terminal", "Open terminal")).alertButton(color)
                    }
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Text(done ? L10n.t("Tutup", "Dismiss") : L10n.t("Nanti", "Later")).alertButton(nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .alertContent()
        }
        .background(AlertBackdrop(reaction: done ? .done : .waiting, color: color, notchHeight: notchHeight))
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
