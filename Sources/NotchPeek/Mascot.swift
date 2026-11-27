import SwiftUI

/// The "Nano" mascot: a 3D-style robot. Glossy dark metal head, black glass visor, glowing LED eyes, and a neon rim light.
/// The LED and rim light colors follow the app status.
enum MascotMood {
    case happy      // online: mint ^ ^ eyes, rim light pulses gently
    case busy       // loading: blue capsule eyes scanning left and right
    case worried    // cache or quota >= 85%: amber capsule eyes, taller
    case sleepy     // offline: dim line eyes
}

/// Expressions used on the alert cards. When set, it replaces the mood's colors and eyes, and the mascot is drawn still
/// (`AlertMascot` moves it).
enum MascotReaction {
    case done, waiting, passed, failed, down, recovered, prayer

    var eye: Color {
        switch self {
        case .done, .passed, .recovered: return Color(red: 0.30, green: 0.90, blue: 0.60)
        case .waiting:                   return Color(red: 1.00, green: 0.71, blue: 0.28)
        case .failed, .down:             return Color(red: 1.00, green: 0.39, blue: 0.44)
        case .prayer:                    return Color(red: 0.91, green: 0.77, blue: 0.41)
        }
    }

    var rimEnd: Color {
        switch self {
        case .done, .passed: return Color(red: 0.42, green: 0.55, blue: 1.00)
        case .waiting:       return Color(red: 1.00, green: 0.37, blue: 0.49)
        case .failed:        return Color(red: 0.71, green: 0.36, blue: 1.00)
        case .down:          return Color(red: 1.00, green: 0.60, blue: 0.24)
        case .recovered:     return Color(red: 0.21, green: 0.79, blue: 1.00)
        case .prayer:        return Color(red: 0.18, green: 0.75, blue: 0.56)
        }
    }
}

/// Rounded rectangle in a 100 x 100 coordinate box.
private struct BoxShape: Shape {
    var x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 100
        let box = CGRect(x: rect.minX + x * k, y: rect.minY + y * k, width: w * k, height: h * k)
        return Path(roundedRect: box, cornerRadius: r * k, style: .continuous)
    }
}

/// ^ curve for happy eyes, in a 100 x 100 box.
private struct ArcShape: Shape {
    var cx: CGFloat
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 100
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var p = Path()
        p.move(to: pt(cx - 9, 56))
        p.addQuadCurve(to: pt(cx + 9, 56), control: pt(cx, 40))
        return p
    }
}

/// Glass highlight (shell and visor), in a 100 x 100 box.
private struct PolyShape: Shape {
    enum Kind { case shellGloss, visorGloss }
    var kind: Kind
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 100
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var p = Path()
        switch kind {
        case .shellGloss:
            p.move(to: pt(20, 30))
            p.addQuadCurve(to: pt(58, 16), control: pt(30, 14))
            p.addQuadCurve(to: pt(28, 40), control: pt(36, 22))
            p.closeSubpath()
        case .visorGloss:
            p.move(to: pt(24, 36))
            p.addQuadCurve(to: pt(76, 36), control: pt(50, 30))
            p.addLine(to: pt(72, 42))
            p.addQuadCurve(to: pt(28, 42), control: pt(50, 37))
            p.closeSubpath()
        }
        return p
    }
}

/// A line or filled path given in the 100 x 100 box.
private struct SketchShape: Shape {
    let draw: @Sendable (inout Path, (CGFloat, CGFloat) -> CGPoint) -> Void
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 100
        var p = Path()
        draw(&p) { CGPoint(x: rect.minX + $0 * k, y: rect.minY + $1 * k) }
        return p
    }
}

struct MascotView: View {
    var mood: MascotMood = .happy
    var reaction: MascotReaction? = nil
    /// A still mascot costs no redraws; the closed notch is on screen all day.
    var animated = true

    private var eyeColor: Color {
        if let reaction { return reaction.eye }
        switch mood {
        case .happy:   return Color(red: 0.24, green: 0.96, blue: 0.82)
        case .busy:    return Color(red: 0.55, green: 0.70, blue: 1.00)
        case .worried: return Color(red: 1.00, green: 0.65, blue: 0.20)
        case .sleepy:  return Color(red: 0.36, green: 0.43, blue: 0.52)
        }
    }

    private var rimEnd: Color {
        if let reaction { return reaction.rimEnd }
        switch mood {
        case .happy:   return Color(red: 0.56, green: 0.42, blue: 1.00)
        case .busy:    return Color(red: 0.69, green: 0.42, blue: 1.00)
        case .worried: return Color(red: 1.00, green: 0.31, blue: 0.48)
        case .sleepy:  return Color(red: 0.23, green: 0.27, blue: 0.38)
        }
    }

    private var sleepy: Bool { reaction == nil && mood == .sleepy }

    /// All animations (blink, scan, breathing) are computed from time inside the TimelineView, without `withAnimation`
    /// or @State, so no animation transaction leaks into the surrounding notch layout.
    var body: some View {
        // Flattened into one picture: composited layer by layer, the blurs painted dark blocks over the face inside the
        // notch. The padding keeps the glow from being cut off at the edge.
        frames
            .padding(4)
            .drawingGroup()
            .padding(-4)
    }

    @ViewBuilder
    private var frames: some View {
        if reaction != nil || !animated {
            content(t: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { ctx in
                content(t: ctx.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    /// Eye height scale: closes briefly every ~4 seconds.
    private func blinkScale(_ t: Double) -> CGFloat {
        let p = t.truncatingRemainder(dividingBy: 4.2)
        guard p < 0.16 else { return 1 }
        return 1 - 0.9 * CGFloat(sin(.pi * p / 0.16))
    }

    private func content(t: Double) -> some View {
        let pulse: Double = mood == .happy ? 0.775 + 0.125 * sin(t * 2 * .pi / 3.2) : 0.65
        let look: CGFloat = mood == .busy ? CGFloat(sin(t * 2 * .pi / 1.6)) : 0
        let blink = blinkScale(t)
        return GeometryReader { g in
            let u = min(g.size.width, g.size.height) / 100   // 1 unit = 1% of the mascot size
            let rim = LinearGradient(colors: [eyeColor, rimEnd],
                                     startPoint: UnitPoint(x: 0.1, y: 0.12),
                                     endPoint: UnitPoint(x: 0.9, y: 0.88))
            let head = BoxShape(x: 9, y: 14, w: 82, h: 72, r: 26)
            let visor = BoxShape(x: 16, y: 29, w: 68, h: 44, r: 19)

            ZStack {
                // Ears (side speakers)
                pod(x: 0.5, u: u, rim: rim)
                pod(x: 92.5, u: u, rim: rim)

                // 3D metal shell
                fillLayer(head, RadialGradient(gradient: Gradient(stops: [
                            .init(color: Color(red: 0.49, green: 0.55, blue: 0.65), location: 0),
                            .init(color: Color(red: 0.18, green: 0.22, blue: 0.31), location: 0.45),
                            .init(color: Color(red: 0.03, green: 0.04, blue: 0.06), location: 1)]),
                                                center: UnitPoint(x: 0.34, y: 0.24),
                                                startRadius: 0, endRadius: 85 * u), u: u)

                // Neon rim light: glow, then a sharp line
                strokeLayer(head, rim, width: 4 * u, u: u)
                    .blur(radius: 2.4 * u)
                    .opacity(sleepy ? 0.35 : pulse)
                strokeLayer(head, rim, width: 1.8 * u, u: u)
                    .opacity(sleepy ? 0.7 : 1)

                // Forehead light
                fillLayer(BoxShape(x: 38, y: 20, w: 24, h: 3, r: 1.5), eyeColor, u: u)
                    .opacity(sleepy ? 0.4 : 0.95)

                // Shell glass highlight
                fillLayer(PolyShape(kind: .shellGloss),
                          LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing), u: u)
                    .blur(radius: 0.8 * u)

                // Black glass visor
                fillLayer(visor,
                          LinearGradient(colors: [Color(red: 0.04, green: 0.06, blue: 0.13),
                                                  Color(red: 0.0, green: 0.01, blue: 0.02)],
                                         startPoint: .top, endPoint: .bottom), u: u)
                strokeLayer(visor, eyeColor.opacity(0.28), width: 0.9 * u, u: u)

                if let reaction {
                    face(reaction, u: u)
                } else {
                    eyes(u: u, look: look, blink: blink)
                }

                fillLayer(PolyShape(kind: .visorGloss), Color.white.opacity(0.07), u: u)

                if reaction == .prayer { peci(u: u) }

                // zzz (offline)
                if sleepy {
                    Text("z")
                        .font(.system(size: 14 * u, weight: .bold))
                        .foregroundStyle(Color(red: 0.49, green: 0.56, blue: 0.65))
                        .position(x: 86 * u, y: 10 * u)
                    Text("z")
                        .font(.system(size: 9 * u, weight: .bold))
                        .foregroundStyle(Color(red: 0.49, green: 0.56, blue: 0.65))
                        .position(x: 96 * u, y: 0 * u)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .opacity(sleepy ? 0.8 : 1)
            .animation(.easeInOut(duration: 0.3), value: mood)
        }
    }

    // MARK: - Parts

    /// Fills a 100 x 100 shape and places it in the mascot's box.
    private func fillLayer<S: Shape, F: ShapeStyle>(_ shape: S, _ style: F, u: CGFloat) -> some View {
        shape.fill(style)
            .frame(width: 100 * u, height: 100 * u)
            .position(x: 50 * u, y: 50 * u)
    }

    /// Strokes a 100 x 100 shape and places it in the mascot's box.
    private func strokeLayer<S: Shape, F: ShapeStyle>(_ shape: S, _ style: F, width: CGFloat,
                                                      cap: CGLineCap = .butt, u: CGFloat) -> some View {
        shape.stroke(style, style: StrokeStyle(lineWidth: width, lineCap: cap))
            .frame(width: 100 * u, height: 100 * u)
            .position(x: 50 * u, y: 50 * u)
    }

    private func pod(x: CGFloat, u: CGFloat, rim: LinearGradient) -> some View {
        let box = BoxShape(x: x, y: 38, w: 7, h: 26, r: 3.5)
        return ZStack {
            fillLayer(box, Color(red: 0.07, green: 0.09, blue: 0.16), u: u)
            strokeLayer(box, rim, width: 1.4 * u, u: u)
            fillLayer(BoxShape(x: x + 2, y: 45, w: 3, h: 12, r: 1.5), eyeColor, u: u)
                .opacity(sleepy ? 0.5 : 0.95)
        }
        .opacity(sleepy ? 0.7 : 1)
    }

    /// LED capsule eye: glow behind, color fill, small white highlight.
    private func pill(cx: CGFloat, h: CGFloat, u: CGFloat) -> some View {
        let w: CGFloat = 13
        let box = BoxShape(x: cx - w / 2, y: 51 - h / 2, w: w, h: h, r: w / 2.3)
        let shine = BoxShape(x: cx - w / 2 + w * 0.25, y: 51 - h / 2 + h * 0.14, w: w * 0.5, h: h * 0.3, r: w * 0.2)
        return ZStack {
            fillLayer(box, eyeColor, u: u).blur(radius: 2.4 * u).opacity(0.9)
            fillLayer(box, eyeColor, u: u)
            fillLayer(shine, Color.white.opacity(0.75), u: u)
        }
    }

    /// Happy ^-shaped eye with a glow.
    private func arc(cx: CGFloat, u: CGFloat) -> some View {
        let shape = ArcShape(cx: cx)
        return ZStack {
            strokeLayer(shape, eyeColor, width: 6 * u, cap: .round, u: u)
                .blur(radius: 2.4 * u).opacity(0.9)
            strokeLayer(shape, eyeColor, width: 5 * u, cap: .round, u: u)
            strokeLayer(shape, Color.white.opacity(0.8), width: 1.6 * u, cap: .round, u: u)
        }
    }

    @ViewBuilder
    private func eyes(u: CGFloat, look: CGFloat, blink: CGFloat) -> some View {
        let anchor = UnitPoint(x: 0.5, y: 0.51)
        switch mood {
        case .happy:
            ZStack {
                arc(cx: 34, u: u)
                arc(cx: 66, u: u)
            }
            .scaleEffect(x: 1, y: blink, anchor: anchor)

        case .busy:     // scanning
            ZStack {
                pill(cx: 34, h: 18, u: u)
                pill(cx: 66, h: 18, u: u)
            }
            .offset(x: look * 5 * u)
            .scaleEffect(x: 1, y: blink, anchor: anchor)

        case .worried:  // alert: taller
            ZStack {
                pill(cx: 34, h: 26, u: u)
                pill(cx: 66, h: 26, u: u)
            }
            .scaleEffect(x: 1, y: blink, anchor: anchor)

        case .sleepy:   // dim line
            ZStack {
                Capsule().fill(eyeColor)
                    .frame(width: 18 * u, height: 2.8 * u)
                    .position(x: 34 * u, y: 52 * u)
                Capsule().fill(eyeColor)
                    .frame(width: 18 * u, height: 2.8 * u)
                    .position(x: 66 * u, y: 52 * u)
            }
        }
    }

    // MARK: - Alert faces

    private func line(u: CGFloat, width: CGFloat = 5.5,
                      _ draw: @escaping @Sendable (inout Path, (CGFloat, CGFloat) -> CGPoint) -> Void) -> some View {
        let shape = SketchShape(draw: draw)
        return ZStack {
            strokeLayer(shape, eyeColor, width: width * u, cap: .round, u: u).blur(radius: 2 * u)
            strokeLayer(shape, eyeColor, width: width * u, cap: .round, u: u)
        }
    }

    /// Both eyes as the same curve: ends at `y`, control point at `bend`.
    private func curvedEyes(u: CGFloat, y: CGFloat, bend: CGFloat) -> some View {
        line(u: u) { p, pt in
            for cx: CGFloat in [34, 66] {
                p.move(to: pt(cx - 9, y))
                p.addQuadCurve(to: pt(cx + 9, y), control: pt(cx, bend))
            }
        }
    }

    private func smile(u: CGFloat, half: CGFloat = 7) -> some View {
        line(u: u, width: 3) { p, pt in
            p.move(to: pt(50 - half, 63))
            p.addQuadCurve(to: pt(50 + half, 63), control: pt(50, 70))
        }
    }

    private func dot(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color: Color, u: CGFloat) -> some View {
        Ellipse().fill(color)
            .frame(width: w * u, height: h * u)
            .position(x: x * u, y: y * u)
    }

    @ViewBuilder
    private func face(_ reaction: MascotReaction, u: CGFloat) -> some View {
        switch reaction {
        case .done:
            curvedEyes(u: u, y: 55, bend: 38)
            smile(u: u)
        case .recovered:
            curvedEyes(u: u, y: 49, bend: 60)
            smile(u: u)
        case .prayer:
            curvedEyes(u: u, y: 49, bend: 58)
            smile(u: u, half: 6)
        case .waiting:
            pill(cx: 35, h: 26, u: u)
            pill(cx: 65, h: 26, u: u)
            dot(x: 50, y: 67, w: 6, h: 6, color: eyeColor, u: u)
        case .passed:
            let gold = Color(red: 1.00, green: 0.85, blue: 0.40)
            let stars = SketchShape { p, pt in
                for cx: CGFloat in [34, 66] {
                    p.addLines([pt(cx, 38), pt(cx + 4, 47), pt(cx + 13, 51), pt(cx + 4, 55),
                                pt(cx, 64), pt(cx - 4, 55), pt(cx - 13, 51), pt(cx - 4, 47)])
                    p.closeSubpath()
                }
            }
            fillLayer(stars, gold, u: u).blur(radius: 2 * u)
            fillLayer(stars, gold, u: u)
            fillLayer(SketchShape { p, pt in
                p.move(to: pt(42, 64))
                p.addQuadCurve(to: pt(58, 64), control: pt(50, 76))
                p.closeSubpath()
            }, eyeColor, u: u)
        case .failed:
            line(u: u) { p, pt in
                for x: CGFloat in [28, 59] {
                    p.move(to: pt(x, 43)); p.addLine(to: pt(x + 13, 56))
                    p.move(to: pt(x + 13, 43)); p.addLine(to: pt(x, 56))
                }
            }
            line(u: u, width: 3) { p, pt in
                p.move(to: pt(42, 66))
                p.addQuadCurve(to: pt(50, 65), control: pt(46, 61))
                p.addQuadCurve(to: pt(58, 65), control: pt(54, 69))
            }
        case .down:
            ForEach([35, 65], id: \.self) { (x: Int) in
                Circle().stroke(eyeColor, lineWidth: 3.5 * u)
                    .frame(width: 20 * u, height: 20 * u)
                    .position(x: CGFloat(x) * u, y: 49 * u)
                dot(x: CGFloat(x), y: 49, w: 6.4, h: 6.4, color: .white, u: u)
            }
            dot(x: 50, y: 66, w: 11, h: 8, color: eyeColor, u: u)
        }
    }

    /// Cap worn on the prayer card.
    private func peci(u: CGFloat) -> some View {
        let cap = SketchShape { p, pt in
            p.move(to: pt(26, 18))
            p.addCurve(to: pt(74, 18), control1: pt(28, -6), control2: pt(72, -6))
            p.addQuadCurve(to: pt(26, 18), control: pt(50, 12))
            p.closeSubpath()
        }
        let band = SketchShape { p, pt in
            p.move(to: pt(29, 12))
            p.addQuadCurve(to: pt(71, 12), control: pt(50, 6))
        }
        return ZStack {
            fillLayer(cap, Color(red: 0.04, green: 0.08, blue: 0.07), u: u)
            strokeLayer(cap, eyeColor, width: 1.6 * u, u: u)
            band.stroke(eyeColor, style: StrokeStyle(lineWidth: 0.9 * u, dash: [2 * u, 2.5 * u]))
                .frame(width: 100 * u, height: 100 * u)
                .position(x: 50 * u, y: 50 * u)
        }
    }
}
