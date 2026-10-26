import SwiftUI

/// The "Nano" mascot: a 3D-style robot. Glossy dark metal head, black glass visor, glowing LED eyes, and a neon rim light.
/// The LED and rim light colors follow the app status.
enum MascotMood {
    case happy      // online: mint ^ ^ eyes, rim light pulses gently
    case busy       // loading: blue capsule eyes scanning left and right
    case worried    // cache or quota >= 85%: amber capsule eyes, taller
    case sleepy     // offline: dim line eyes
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

struct MascotView: View {
    var mood: MascotMood

    private var eyeColor: Color {
        switch mood {
        case .happy:   return Color(red: 0.24, green: 0.96, blue: 0.82)
        case .busy:    return Color(red: 0.55, green: 0.70, blue: 1.00)
        case .worried: return Color(red: 1.00, green: 0.65, blue: 0.20)
        case .sleepy:  return Color(red: 0.36, green: 0.43, blue: 0.52)
        }
    }

    private var rimEnd: Color {
        switch mood {
        case .happy:   return Color(red: 0.56, green: 0.42, blue: 1.00)
        case .busy:    return Color(red: 0.69, green: 0.42, blue: 1.00)
        case .worried: return Color(red: 1.00, green: 0.31, blue: 0.48)
        case .sleepy:  return Color(red: 0.23, green: 0.27, blue: 0.38)
        }
    }

    private var sleepy: Bool { mood == .sleepy }

    /// All animations (blink, scan, breathing) are computed from time inside the TimelineView, without `withAnimation`
    /// or @State, so no animation transaction leaks into the surrounding notch layout.
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { ctx in
            content(t: ctx.date.timeIntervalSinceReferenceDate)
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

                eyes(u: u, look: look, blink: blink)

                fillLayer(PolyShape(kind: .visorGloss), Color.white.opacity(0.07), u: u)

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
}
