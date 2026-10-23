import SwiftUI

/// The app's pint: a stout tulip glass (`TulipGlass`), cream head over dark stout, a thick clear base, and a
/// thin gold line where the split should be. No letters, no logo. `boundary` (0 at the rim, 1 at the base) is
/// animatable, so the head can settle onto the line.
struct PintMark: View, Animatable {
    /// Where the cream meets the stout, as a fraction of the glass height.
    var boundary: CGFloat = PintMark.target
    var showsTarget = true

    /// The gold line's position, matching the unbranded scoring default (0.40 from the rim).
    static let target: CGFloat = 0.40
    /// How far below the rim the liquid starts.
    private let liquidTop: CGFloat = 0.05
    /// Where the liquid ends and the heavy glass base begins.
    private let liquidBottom: CGFloat = 0.93

    var animatableData: CGFloat {
        get { boundary }
        set { boundary = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let cx = w / 2
            let outline = max(1, w * 0.02)
            // Inset by half the outline, so the stroke at the belly isn't cut off by the frame.
            let glass = TulipGlass().path(in: CGRect(origin: .zero, size: size).insetBy(dx: outline / 2, dy: outline / 2))

            var inside = context
            inside.clip(to: glass)

            let headTop = liquidTop * h
            let bottom = liquidBottom * h
            let split = min(bottom, max(headTop, boundary * h))
            inside.fill(
                Path(CGRect(x: 0, y: headTop, width: w, height: split - headTop)),
                with: .linearGradient(
                    Gradient(colors: [Color.foam, Color(hex: 0xD9C7A6)]),
                    startPoint: CGPoint(x: 0, y: headTop),
                    endPoint: CGPoint(x: 0, y: split)
                )
            )
            inside.fill(
                Path(CGRect(x: 0, y: split, width: w, height: bottom - split)),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x3B1A10), Color(hex: 0x0B0605), Color(hex: 0x0B0605), Color(hex: 0x3B1A10)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: w, y: 0)
                )
            )
            // The thick clear base of the glass.
            inside.fill(Path(CGRect(x: 0, y: bottom, width: w, height: h - bottom)), with: .color(.white.opacity(0.14)))
            // A highlight that follows the curve of the glass.
            var highlight = Path()
            highlight.move(to: CGPoint(x: cx - w * 0.36, y: h * 0.12))
            highlight.addQuadCurve(to: CGPoint(x: cx - w * 0.22, y: h * 0.84), control: CGPoint(x: cx - w * 0.42, y: h * 0.42))
            inside.stroke(highlight, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: max(1, w * 0.05), lineCap: .round))

            context.stroke(glass, with: .color(.white.opacity(0.22)), lineWidth: outline)

            if showsTarget {
                let y = Self.target * h
                var line = Path()
                line.move(to: CGPoint(x: -w * 0.08, y: y))
                line.addLine(to: CGPoint(x: w * 1.08, y: y))
                context.stroke(line, with: .color(.gold), lineWidth: max(1.5, w * 0.025))
            }
        }
        .aspectRatio(TulipGlass.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: Spacing.xl) {
        PintMark().frame(width: 72)
        PintMark(boundary: 0.2).frame(width: 72)
        PintMark(boundary: 0.55, showsTarget: false).frame(width: 72)
    }
    .screenBackground()
}
