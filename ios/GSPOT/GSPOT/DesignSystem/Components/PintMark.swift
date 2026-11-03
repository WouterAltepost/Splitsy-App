import SwiftUI

/// The app's pint, drawn like the app icon: a stout tulip glass (`TulipGlass`) with a domed cream head over
/// ruby-black stout, a thick clear base, and a thin gold line where the split should be. No letters, no logo.
///
/// Besides the settled pint it can draw every moment of a pour, which the loading screen plays:
/// `fill` raises the liquid, `settle` turns the tan surge into dark stout under a cream head, and
/// `lineProgress` draws the gold line out from the middle. `boundary` is animatable, so the head can settle
/// onto the line. The frame has room around the glass for the line's ends and the dome; size it with
/// `PintMark.aspectRatio` and place the glass with `glassRect(in:)`.
struct PintMark: View, Animatable {
    /// Where the cream meets the stout, as a fraction of the glass height (0 at the rim).
    var boundary: CGFloat = PintMark.target
    var showsTarget = true
    /// How full the glass is: 0 empty, 1 to the rim.
    var fill: CGFloat = 1
    /// 0 is the cloudy tan surge right after the pour, 1 is settled stout under a cream head.
    var settle: CGFloat = 1
    /// How much of the gold line is drawn, out from the middle.
    var lineProgress: CGFloat = 1
    /// Seconds since the pour began; moves the sinking surge bubbles. Nil draws none.
    var bubbleTime: Double? = nil

    /// The gold line's position: right where cream meets stout in a full, settled pint.
    static let target: CGFloat = 0.17
    /// Room around the glass: each side, as a share of the glass width (for the line), and on top, as a share
    /// of the glass height (for the dome).
    static let sideRoom: CGFloat = 0.1
    static let topRoom: CGFloat = 0.04
    /// Width over height of the whole frame.
    static let aspectRatio: CGFloat = (1 + 2 * sideRoom) * TulipGlass.aspectRatio / (1 + topRoom)

    /// Where the liquid ends and the heavy glass base begins.
    private static let liquidBottom: CGFloat = 0.92
    private static let domeHeight: CGFloat = 0.035

    /// The glass inside a frame of `size`.
    static func glassRect(in size: CGSize) -> CGRect {
        let width = size.width / (1 + 2 * sideRoom)
        let height = width / TulipGlass.aspectRatio
        return CGRect(x: width * sideRoom, y: height * topRoom, width: width, height: height)
    }

    var animatableData: CGFloat {
        get { boundary }
        set { boundary = newValue }
    }

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let g = Self.glassRect(in: size)
        let w = g.width
        let h = g.height
        func y(_ t: CGFloat) -> CGFloat { g.minY + t * h }
        let outline = max(1, w * 0.018)
        let glassRect = g.insetBy(dx: outline / 2, dy: outline / 2)
        let glass = TulipGlass().path(in: glassRect)

        let fill = min(max(fill, 0), 1)
        let settle = min(max(settle, 0), 1)
        let bottom = y(Self.liquidBottom)
        let surface = bottom - fill * (bottom - y(0))
        let split = max(surface, y(boundary))
        // The head turns cream in the second half of the settle; the stout darkens from the bottom up.
        let headOpacity = smoothstep(settle, from: 0.25, to: 0.9)
        let darkFront = bottom - settle * (bottom - split)

        var inside = context
        inside.clip(to: glass)
        // Empty glass, faintly lit.
        inside.fill(Path(CGRect(x: g.minX, y: g.minY, width: w, height: surface - g.minY)), with: .color(.white.opacity(0.04)))

        if fill > 0 {
            // The surge: cloudy tan, lighter towards the top.
            inside.fill(
                Path(CGRect(x: g.minX, y: surface, width: w, height: darkFront - surface)),
                with: .linearGradient(
                    Gradient(colors: [PintColor.surgeLight, PintColor.surgeDark]),
                    startPoint: CGPoint(x: 0, y: surface), endPoint: CGPoint(x: 0, y: bottom)
                )
            )
            // Settled stout: ruby where the glass is thin, near-black in the middle.
            if darkFront < bottom {
                let stout = Path(CGRect(x: g.minX, y: darkFront, width: w, height: bottom - darkFront))
                inside.fill(stout, with: .linearGradient(
                    Gradient(stops: [
                        .init(color: PintColor.ruby, location: 0), .init(color: PintColor.rubyDeep, location: 0.12),
                        .init(color: PintColor.stout, location: 0.35), .init(color: PintColor.stout, location: 0.65),
                        .init(color: PintColor.rubyDeep, location: 0.88), .init(color: PintColor.ruby.opacity(0.85), location: 1),
                    ]),
                    startPoint: CGPoint(x: g.minX, y: 0), endPoint: CGPoint(x: g.maxX, y: 0)
                ))
                inside.fill(stout, with: .linearGradient(
                    Gradient(colors: [PintColor.ruby.opacity(0), PintColor.ruby.opacity(0.45)]),
                    startPoint: CGPoint(x: 0, y: bottom - h * 0.16), endPoint: CGPoint(x: 0, y: bottom)
                ))
            }
            // Bubbles sinking through the surge (stout bubbles go down).
            if let bubbleTime, settle < 1 {
                drawBubbles(in: &inside, glass: g, top: surface, bottom: darkFront, time: bubbleTime, opacity: 0.55 * (1 - settle))
            }
            // The cream head, with a darker collar and a soft edge into the stout.
            if split > surface, headOpacity > 0 {
                var head = inside
                head.opacity = headOpacity
                let headRect = CGRect(x: g.minX, y: surface, width: w, height: split - surface)
                head.fill(Path(headRect), with: .linearGradient(
                    Gradient(stops: [
                        .init(color: PintColor.headTop, location: 0), .init(color: PintColor.head, location: 0.55),
                        .init(color: PintColor.headShade, location: 1),
                    ]),
                    startPoint: CGPoint(x: 0, y: surface), endPoint: CGPoint(x: 0, y: split)
                ))
                head.fill(Path(headRect), with: .linearGradient(
                    Gradient(colors: [PintColor.headCollar.opacity(0), PintColor.headCollar.opacity(0.55)]),
                    startPoint: CGPoint(x: 0, y: split - h * 0.035), endPoint: CGPoint(x: 0, y: split)
                ))
                head.fill(Path(CGRect(x: g.minX, y: split, width: w, height: h * 0.025)), with: .linearGradient(
                    Gradient(colors: [PintColor.headCollar.opacity(0.75), PintColor.rubyDeep.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: split), endPoint: CGPoint(x: 0, y: split + h * 0.025)
                ))
            }
        }

        // The thick clear base.
        inside.fill(Path(CGRect(x: g.minX, y: bottom, width: w, height: g.maxY - bottom)), with: .linearGradient(
            Gradient(colors: [.white.opacity(0.05), .white.opacity(0.12)]),
            startPoint: CGPoint(x: 0, y: bottom), endPoint: CGPoint(x: 0, y: g.maxY)
        ))
        inside.fill(Path(CGRect(x: g.minX, y: bottom, width: w, height: max(0.5, h * 0.004))), with: .color(.white.opacity(0.14)))
        // Reflections that follow the curve of the glass.
        for (dx, alpha, width) in [(-0.34, 0.16, 0.055), (0.30, 0.07, 0.025)] as [(CGFloat, Double, CGFloat)] {
            var reflection = Path()
            reflection.move(to: CGPoint(x: g.midX + w * dx, y: g.minY + h * 0.09))
            reflection.addQuadCurve(
                to: CGPoint(x: g.midX + w * dx * 0.62, y: g.minY + h * 0.86),
                control: CGPoint(x: g.midX + w * dx * 1.24, y: g.minY + h * 0.40)
            )
            inside.stroke(reflection, with: .color(.white.opacity(alpha)), style: StrokeStyle(lineWidth: max(1, w * width), lineCap: .round))
        }

        // A full, settled pint domes slightly above the rim.
        if fill >= 0.999, headOpacity > 0 {
            let left = CGPoint(x: g.midX - w * (TulipGlass.rimHalf - 0.01), y: g.minY)
            let right = CGPoint(x: g.midX + w * (TulipGlass.rimHalf - 0.01), y: g.minY)
            let lift = h * Self.domeHeight * 1.3 * headOpacity
            var dome = Path()
            dome.move(to: left)
            dome.addCurve(
                to: right,
                control1: CGPoint(x: left.x + w * 0.12, y: g.minY - lift),
                control2: CGPoint(x: right.x - w * 0.12, y: g.minY - lift)
            )
            dome.closeSubpath()
            context.fill(dome, with: .color(PintColor.headTop))
        }

        context.stroke(TulipGlass.sides(in: glassRect), with: .color(.white.opacity(0.26)), style: StrokeStyle(lineWidth: outline, lineJoin: .round))

        if showsTarget, lineProgress > 0 {
            let lineY = y(Self.target)
            let half = w * 0.56 * min(lineProgress, 1)
            var line = Path()
            line.move(to: CGPoint(x: g.midX - half, y: lineY))
            line.addLine(to: CGPoint(x: g.midX + half, y: lineY))
            context.stroke(line, with: .color(.gold), lineWidth: max(1.5, w * 0.024))
        }
    }

    /// Small cream specks drifting down through the surge, each on its own lane and speed.
    private func drawBubbles(in context: inout GraphicsContext, glass g: CGRect, top: CGFloat, bottom: CGFloat, time: Double, opacity: Double) {
        guard bottom - top > 2, opacity > 0.01 else { return }
        for i in 0..<28 {
            let seed = Double(i) * 0.618_034
            let lane = (seed * 7.3).truncatingRemainder(dividingBy: 1)
            let speed = 0.35 + (seed * 3.1).truncatingRemainder(dividingBy: 1) * 0.45
            let progress = (seed + time * speed).truncatingRemainder(dividingBy: 1)
            let x = g.minX + g.width * (0.16 + 0.68 * lane)
            let yPos = top + (bottom - top) * progress
            let radius = g.width * (0.008 + 0.006 * (seed * 5.7).truncatingRemainder(dividingBy: 1))
            context.fill(
                Path(ellipseIn: CGRect(x: x - radius, y: yPos - radius, width: radius * 2, height: radius * 2)),
                with: .color(PintColor.headTop.opacity(opacity * (1 - progress * 0.6)))
            )
        }
    }

    private func smoothstep(_ value: CGFloat, from lower: CGFloat, to upper: CGFloat) -> Double {
        let t = min(max((value - lower) / (upper - lower), 0), 1)
        return Double(t * t * (3 - 2 * t))
    }
}

#Preview {
    HStack(spacing: Spacing.l) {
        PintMark().frame(width: 72)
        PintMark(fill: 0.6, settle: 0, bubbleTime: 0.4).frame(width: 72)
        PintMark(settle: 0.5, bubbleTime: 1.2).frame(width: 72)
        PintMark(boundary: 0.4, showsTarget: false).frame(width: 72)
    }
    .screenBackground()
}
