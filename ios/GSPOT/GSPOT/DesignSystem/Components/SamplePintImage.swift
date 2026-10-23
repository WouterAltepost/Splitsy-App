import SwiftUI

/// A drawn stand-in for a pint photo, used by previews and the Component Gallery until real scans exist.
/// Deliberately has no lettering or logo on the glass.
struct SamplePintImage: View {
    /// Fake measurements that line up with the drawing.
    static let measurements = OverlayMeasurements(
        gTopY: 0.33,
        gBottomY: 0.53,
        glassRimY: 0.10,
        glassBaseY: 0.90,
        boundaryY: 0.405
    )
    /// The middle of the fake G.
    static let targetY = 0.43

    /// Where the drawn glass sits, normalized from the top left (for `PintLoader` previews).
    static let glassBox = CGRect(x: 0.24, y: 0.08, width: 0.52, height: 0.84)

    /// The drawing as a 3:4 bitmap, for previews and DEBUG screens that need a "photo".
    static var uiImage: UIImage {
        let renderer = ImageRenderer(content: SamplePintImage().frame(width: 600, height: 800))
        renderer.scale = 1
        return renderer.uiImage ?? UIImage()
    }

    private let liquidTopY = 0.30

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let m = Self.measurements
            let rimY = (m.glassRimY ?? 0) * h
            let baseY = (m.glassBaseY ?? 1) * h
            let boundaryY = (m.boundaryY ?? 0.5) * h
            let liquidTop = liquidTopY * h

            // Warm, dim bar backdrop.
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0x3A2A1C), Color(hex: 0x120E0B)]),
                    center: CGPoint(x: w * 0.5, y: h * 0.35),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.8
                )
            )

            // A slightly tapered pint glass.
            let topHalf = w * 0.26
            let bottomHalf = w * 0.19
            func halfWidth(at y: CGFloat) -> CGFloat {
                topHalf + (bottomHalf - topHalf) * (y - rimY) / (baseY - rimY)
            }
            let cx = w / 2
            let glass = Path { p in
                p.move(to: CGPoint(x: cx - topHalf, y: rimY))
                p.addLine(to: CGPoint(x: cx + topHalf, y: rimY))
                p.addLine(to: CGPoint(x: cx + bottomHalf, y: baseY))
                p.addLine(to: CGPoint(x: cx - bottomHalf, y: baseY))
                p.closeSubpath()
            }

            var inside = context
            inside.clip(to: glass)

            // Cream head.
            inside.fill(
                Path(CGRect(x: 0, y: liquidTop, width: w, height: boundaryY - liquidTop)),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xF6EEDF), Color(hex: 0xD9C7A6)]),
                    startPoint: CGPoint(x: 0, y: liquidTop),
                    endPoint: CGPoint(x: 0, y: boundaryY)
                )
            )
            // Dark stout with a hint of ruby at the edges.
            inside.fill(
                Path(CGRect(x: 0, y: boundaryY, width: w, height: baseY - boundaryY)),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x3B1A10), Color(hex: 0x0B0605), Color(hex: 0x0B0605), Color(hex: 0x3B1A10)]),
                    startPoint: CGPoint(x: cx - topHalf, y: 0),
                    endPoint: CGPoint(x: cx + topHalf, y: 0)
                )
            )
            // Glass highlight.
            let streakX = cx - halfWidth(at: h * 0.5) * 0.7
            inside.fill(
                Path(roundedRect: CGRect(x: streakX, y: rimY + h * 0.04, width: w * 0.025, height: (baseY - rimY) * 0.8), cornerRadius: w * 0.0125),
                with: .color(.white.opacity(0.12))
            )

            context.stroke(glass, with: .color(.white.opacity(0.3)), lineWidth: 2)
            context.fill(
                Path(roundedRect: CGRect(x: cx - bottomHalf, y: baseY, width: bottomHalf * 2, height: h * 0.025), cornerRadius: 2),
                with: .color(.white.opacity(0.18))
            )
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .accessibilityLabel("Sample pint photo")
    }
}

#Preview {
    SamplePintImage()
        .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
        .padding(Spacing.screen)
        .screenBackground()
}
