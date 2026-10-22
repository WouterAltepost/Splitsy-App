import SwiftUI

/// The app's abstract pint: a tapered glass, cream head over dark stout, and a thin gold line where
/// the split should be. No letters, no logo. `boundary` (0 at the rim, 1 at the base) is animatable,
/// so the head can settle onto the line.
struct PintMark: View, Animatable {
    /// Where the cream meets the stout, as a fraction of the glass height.
    var boundary: CGFloat = PintMark.target
    var showsTarget = true

    /// The gold line's position, matching the unbranded scoring default (0.40 from the rim).
    static let target: CGFloat = 0.40
    /// How far below the rim the liquid starts.
    private let liquidTop: CGFloat = 0.06

    var animatableData: CGFloat {
        get { boundary }
        set { boundary = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let topHalf = w * 0.5
            let bottomHalf = w * 0.36
            let cx = w / 2

            let glass = Path { p in
                p.move(to: CGPoint(x: cx - topHalf, y: 0))
                p.addLine(to: CGPoint(x: cx + topHalf, y: 0))
                p.addLine(to: CGPoint(x: cx + bottomHalf, y: h))
                p.addLine(to: CGPoint(x: cx - bottomHalf, y: h))
                p.closeSubpath()
            }

            var inside = context
            inside.clip(to: glass)

            let headTop = liquidTop * h
            let split = max(headTop, boundary * h)
            inside.fill(
                Path(CGRect(x: 0, y: headTop, width: w, height: split - headTop)),
                with: .linearGradient(
                    Gradient(colors: [Color.foam, Color(hex: 0xD9C7A6)]),
                    startPoint: CGPoint(x: 0, y: headTop),
                    endPoint: CGPoint(x: 0, y: split)
                )
            )
            inside.fill(
                Path(CGRect(x: 0, y: split, width: w, height: h - split)),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x3B1A10), Color(hex: 0x0B0605), Color(hex: 0x0B0605), Color(hex: 0x3B1A10)]),
                    startPoint: CGPoint(x: cx - topHalf, y: 0),
                    endPoint: CGPoint(x: cx + topHalf, y: 0)
                )
            )
            // Glass highlight.
            inside.fill(
                Path(roundedRect: CGRect(x: w * 0.16, y: h * 0.08, width: w * 0.05, height: h * 0.78), cornerRadius: w * 0.025),
                with: .color(.white.opacity(0.1))
            )

            context.stroke(glass, with: .color(.white.opacity(0.22)), lineWidth: max(1, w * 0.02))

            if showsTarget {
                let y = Self.target * h
                var line = Path()
                line.move(to: CGPoint(x: -w * 0.08, y: y))
                line.addLine(to: CGPoint(x: w * 1.08, y: y))
                context.stroke(line, with: .color(.gold), lineWidth: max(1.5, w * 0.025))
            }
        }
        .aspectRatio(0.72, contentMode: .fit)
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
