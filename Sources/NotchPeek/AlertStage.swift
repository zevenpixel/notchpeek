import SwiftUI

// Shared pieces of the alert cards (Claude and notices): the backdrop with the mascot on the right, and the text styles.

/// Black, so it blends with the notch, lit by the status color behind the mascot. Prayer swaps the rings for a mihrab.
struct AlertBackdrop: View {
    let reaction: MascotReaction
    let color: Color
    let notchHeight: CGFloat

    private var prayer: Bool { reaction == .prayer }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
            RadialGradient(colors: [prayer ? Color(red: 0.06, green: 0.36, blue: 0.26) : color.opacity(0.36), .clear],
                           center: UnitPoint(x: 0.87, y: 0.74), startRadius: 0, endRadius: 170)
            if prayer {
                EightPointStars()
                    .stroke(PrayerBackground.gold.opacity(0.2), lineWidth: 0.8)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black, location: 0.92)],
                                         startPoint: .leading, endPoint: .trailing))
                    .padding(.top, notchHeight)
            }
            GeometryReader { g in
                let center = CGPoint(x: g.size.width - 62, y: notchHeight + (g.size.height - notchHeight) / 2 + 9)
                if prayer {
                    mihrab(height: g.size.height - notchHeight - 4)
                        .position(x: center.x, y: notchHeight + 4 + (g.size.height - notchHeight - 4) / 2)
                } else {
                    rings.position(x: center.x + 6, y: center.y)
                }
                AlertMascot(reaction: reaction)
                    .position(center)
            }
        }
        .allowsHitTesting(false)
    }

    private var rings: some View {
        ZStack {
            Circle().fill(color.opacity(0.06)).frame(width: 196, height: 196)
            Circle().stroke(color.opacity(0.28), lineWidth: 1).frame(width: 156, height: 156)
        }
    }

    private func mihrab(height: CGFloat) -> some View {
        let gold = PrayerBackground.gold
        return ZStack(alignment: .top) {
            MihrabArch().fill(gold.opacity(0.05))
            MihrabArch().stroke(gold.opacity(0.85), lineWidth: 1.3)
            MihrabArch().stroke(gold.opacity(0.4), lineWidth: 0.8)
                .padding(.horizontal, 7)
                .padding(.top, 10)
            Image(systemName: "moon.fill")
                .font(.system(size: 9))
                .foregroundStyle(gold)
                .padding(.top, 16)
        }
        .frame(width: 108, height: height)
    }
}

/// Each reaction's mascot drawn once to a bitmap. Moving the live view over its blur layers painted dark blocks on top of
/// the face, and a bitmap is also much cheaper to move.
@MainActor
private enum MascotImage {
    /// Room around the 92 pt mascot for its glow and the prayer cap.
    static let side: CGFloat = 116
    private static var cache: [MascotReaction: CGImage] = [:]

    static func get(_ reaction: MascotReaction) -> CGImage? {
        if let image = cache[reaction] { return image }
        let renderer = ImageRenderer(content: MascotView(reaction: reaction)
            .frame(width: 92, height: 92)
            .frame(width: side, height: side))
        renderer.scale = 3
        cache[reaction] = renderer.cgImage
        return renderer.cgImage
    }
}

/// The mascot plays its reaction for a few cycles and then holds its resting pose, with the timeline paused,
/// so a card that stays open costs no redraws.
struct AlertMascot: View {
    let reaction: MascotReaction

    @State private var start = Date()
    @State private var settled = false

    var body: some View {
        let motion = reaction.motion
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: settled)) { ctx in
            let elapsed = max(0, ctx.date.timeIntervalSince(start))
            let pose = motion.pose(settled ? 0 : elapsed.truncatingRemainder(dividingBy: motion.period) / motion.period)
            image
                .scaleEffect(x: pose.scaleX, y: pose.scaleY, anchor: UnitPoint(x: 0.5, y: 0.9))
                .rotationEffect(.degrees(pose.angle))
                .offset(x: pose.x, y: pose.y)
        }
        .frame(width: 92, height: 92)
        .background(alignment: .bottom) {
            Ellipse().fill(reaction.eye.opacity(0.3))
                .frame(width: 56, height: 7)
                .blur(radius: 3)
                .offset(y: 3)
        }
        .task {
            try? await Task.sleep(nanoseconds: UInt64(motion.period * motion.cycles * 1_000_000_000))
            if !Task.isCancelled { settled = true }
        }
    }

    @ViewBuilder
    private var image: some View {
        if let cg = MascotImage.get(reaction) {
            Image(decorative: cg, scale: 3)
                .frame(width: MascotImage.side, height: MascotImage.side)
        }
    }
}

private struct Pose {
    var x: Double = 0, y: Double = 0, angle: Double = 0, scaleX: Double = 1, scaleY: Double = 1
}

/// One cycle as key poses at fractions of the period; the first and last are the resting pose.
private struct Motion {
    let period: TimeInterval
    let cycles: Double
    let keys: [(at: Double, pose: Pose)]

    func pose(_ p: Double) -> Pose {
        guard let next = keys.firstIndex(where: { $0.at >= p }), next > 0 else { return keys[0].pose }
        let a = keys[next - 1], b = keys[next]
        var f = (p - a.at) / (b.at - a.at)
        f = f * f * (3 - 2 * f)   // ease in-out
        func mix(_ k: KeyPath<Pose, Double>) -> Double { a.pose[keyPath: k] + (b.pose[keyPath: k] - a.pose[keyPath: k]) * f }
        return Pose(x: mix(\.x), y: mix(\.y), angle: mix(\.angle), scaleX: mix(\.scaleX), scaleY: mix(\.scaleY))
    }
}

private extension MascotReaction {
    var motion: Motion {
        switch self {
        case .done, .passed:   // hop (passed also rocks)
            let rock: Double = self == .passed ? 5 : 0
            return Motion(period: 1.5, cycles: 3, keys: [
                (0, Pose()), (0.15, Pose(angle: -rock, scaleX: 1.07, scaleY: 0.92)),
                (0.32, Pose(y: -9, scaleX: 0.97, scaleY: 1.04)), (0.45, Pose(angle: rock, scaleX: 1.05, scaleY: 0.94)),
                (0.55, Pose()), (1, Pose())])
        case .waiting:         // head tilt
            return Motion(period: 2, cycles: 2, keys: [(0, Pose(angle: -8)), (0.5, Pose(angle: 7)), (1, Pose(angle: -8))])
        case .failed:          // head shake, then slump
            return Motion(period: 2.4, cycles: 2, keys: [
                (0, Pose(y: 3)), (0.08, Pose(y: 3, angle: -6)), (0.16, Pose(y: 3, angle: 6)),
                (0.24, Pose(y: 3, angle: -6)), (0.32, Pose(y: 3, angle: 6)),
                (0.6, Pose(y: 6, scaleX: 1.03, scaleY: 0.95)), (1, Pose(y: 3))])
        case .down:            // tremble
            return Motion(period: 0.6, cycles: 5, keys: [
                (0, Pose()), (0.2, Pose(x: -3, angle: -2)), (0.4, Pose(x: 3, angle: 2)),
                (0.6, Pose(x: -3, angle: -2)), (0.8, Pose(x: 3, angle: 2)), (1, Pose())])
        case .recovered:       // relieved sigh
            return Motion(period: 2.6, cycles: 2, keys: [
                (0, Pose()), (0.4, Pose(y: -3, scaleX: 1.05, scaleY: 1.07)),
                (0.7, Pose(scaleX: 1.04, scaleY: 0.95)), (1, Pose())])
        case .prayer:          // one slow float
            return Motion(period: 3.6, cycles: 1, keys: [(0, Pose(y: 2)), (0.5, Pose(y: -3)), (1, Pose(y: 2))])
        }
    }
}

struct AlertHeading: View {
    let kicker: String
    let color: Color
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(kicker.uppercased())
                .font(.system(size: 9, weight: .heavy).monospacedDigit())
                .tracking(1.2)
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
    }
}

extension View {
    /// Text column: leaves the right side of the card to the mascot.
    func alertContent() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, 20)
            .padding(.trailing, 124)
            .padding(.top, 8)
            .padding(.bottom, 13)
    }

    func alertSubtitle() -> some View {
        font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1).padding(.top, 1)
    }

    func alertDetail() -> some View {
        font(.system(size: 11)).foregroundStyle(.white.opacity(0.78))
    }

    /// Capsule button label; nil color is the secondary style.
    func alertButton(_ color: Color?) -> some View {
        font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(color == nil ? Color.white : Color.black.opacity(0.85))
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background(Capsule().fill(color ?? Color.white.opacity(0.1)))
    }
}
