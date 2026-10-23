import SwiftUI

/// The classic stout tulip pint, in outline: a rim slightly narrower than the belly, the belly about a quarter
/// of the way down, then a long, gentle taper to a narrow base. A generic glass shape; no letters, no logo.
/// Draw it in a frame with `TulipGlass.aspectRatio` (width / height).
nonisolated struct TulipGlass: Shape {
    /// Width over height of the real glass.
    static let aspectRatio: CGFloat = 0.56

    /// Half-widths as a share of the frame's width, and the belly's height as a share of its height.
    static let rimHalf: CGFloat = 0.42
    static let bellyHalf: CGFloat = 0.5
    static let baseHalf: CGFloat = 0.3
    static let bellyY: CGFloat = 0.24

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let cx = rect.midX
        func x(_ half: CGFloat, _ side: CGFloat) -> CGFloat { cx + side * half * w }
        func y(_ t: CGFloat) -> CGFloat { rect.minY + t * h }

        return Path { p in
            // Left side, rim to base.
            p.move(to: CGPoint(x: x(Self.rimHalf, -1), y: y(0)))
            p.addCurve(
                to: CGPoint(x: x(Self.bellyHalf, -1), y: y(Self.bellyY)),
                control1: CGPoint(x: x(0.45, -1), y: y(0.07)),
                control2: CGPoint(x: x(Self.bellyHalf, -1), y: y(0.15))
            )
            p.addCurve(
                to: CGPoint(x: x(Self.baseHalf, -1), y: y(1)),
                control1: CGPoint(x: x(Self.bellyHalf, -1), y: y(0.42)),
                control2: CGPoint(x: x(0.32, -1), y: y(0.64))
            )
            p.addLine(to: CGPoint(x: x(Self.baseHalf, 1), y: y(1)))
            // Right side, base to rim.
            p.addCurve(
                to: CGPoint(x: x(Self.bellyHalf, 1), y: y(Self.bellyY)),
                control1: CGPoint(x: x(0.32, 1), y: y(0.64)),
                control2: CGPoint(x: x(Self.bellyHalf, 1), y: y(0.42))
            )
            p.addCurve(
                to: CGPoint(x: x(Self.rimHalf, 1), y: y(0)),
                control1: CGPoint(x: x(Self.bellyHalf, 1), y: y(0.15)),
                control2: CGPoint(x: x(0.45, 1), y: y(0.07))
            )
            p.closeSubpath()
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
