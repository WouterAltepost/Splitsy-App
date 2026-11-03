import SwiftUI

/// The classic stout tulip pint, in outline: a rim slightly narrower than the belly, the belly about a quarter
/// of the way down, then a long, gentle taper to a narrow base. A generic glass shape; no letters, no logo.
/// Draw it in a frame with `TulipGlass.aspectRatio` (width / height).
nonisolated struct TulipGlass: Shape {
    /// Width over height of the real glass.
    static let aspectRatio: CGFloat = 0.52

    /// Half-widths as a share of the frame's width, and the belly's height as a share of its height.
    static let rimHalf: CGFloat = 0.43
    static let bellyHalf: CGFloat = 0.5
    static let baseHalf: CGFloat = 0.31
    static let bellyY: CGFloat = 0.22

    func path(in rect: CGRect) -> Path {
        var path = Self.sides(in: rect)
        path.closeSubpath()
        return path
    }

    /// The outline without the rim: left side down, across the base, right side up. Stroke this when
    /// something (a domed head) sits on top of the glass, so no line cuts through it.
    static func sides(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let cx = rect.midX
        func x(_ half: CGFloat, _ side: CGFloat) -> CGFloat { cx + side * half * w }
        func y(_ t: CGFloat) -> CGFloat { rect.minY + t * h }

        return Path { p in
            // Left side, rim to base.
            p.move(to: CGPoint(x: x(rimHalf, -1), y: y(0)))
            p.addCurve(
                to: CGPoint(x: x(bellyHalf, -1), y: y(bellyY)),
                control1: CGPoint(x: x(0.46, -1), y: y(0.06)),
                control2: CGPoint(x: x(bellyHalf, -1), y: y(0.13))
            )
            p.addCurve(
                to: CGPoint(x: x(baseHalf, -1), y: y(1)),
                control1: CGPoint(x: x(bellyHalf, -1), y: y(0.40)),
                control2: CGPoint(x: x(0.33, -1), y: y(0.66))
            )
            p.addLine(to: CGPoint(x: x(baseHalf, 1), y: y(1)))
            // Right side, base to rim.
            p.addCurve(
                to: CGPoint(x: x(bellyHalf, 1), y: y(bellyY)),
                control1: CGPoint(x: x(0.33, 1), y: y(0.66)),
                control2: CGPoint(x: x(bellyHalf, 1), y: y(0.40))
            )
            p.addCurve(
                to: CGPoint(x: x(rimHalf, 1), y: y(0)),
                control1: CGPoint(x: x(bellyHalf, 1), y: y(0.13)),
                control2: CGPoint(x: x(0.46, 1), y: y(0.06))
            )
        }
    }
}

#Preview {
    TulipGlass()
        .stroke(.foam, lineWidth: 2)
        .aspectRatio(TulipGlass.aspectRatio, contentMode: .fit)
        .frame(height: 300)
        .screenBackground()
}
