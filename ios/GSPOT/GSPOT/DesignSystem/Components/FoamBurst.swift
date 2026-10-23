import SwiftUI

/// A short burst of cream bubbles, for a perfect split or a competition win. Plays once when it appears.
/// Leave it out under Reduce Motion.
struct FoamBurst: View {
    /// Where the burst starts, as a fraction of the view's size.
    var origin = UnitPoint(x: 0.5, y: 0.62)
    var particleCount = 36

    @State private var start = Date.now
    @State private var particles: [(angle: Double, speed: Double, radius: Double)] = []

    private let duration: TimeInterval = 1.2

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t < duration else { return }
                let progress = t / duration
                let center = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
                for p in particles {
                    let distance = p.speed * t * (1 - progress * 0.4)
                    let point = CGPoint(x: center.x + cos(p.angle) * distance, y: center.y + sin(p.angle) * distance)
                    let r = p.radius * (1 - progress * 0.5)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color.foam.opacity(0.85 * (1 - progress)))
                    )
                }
            }
        }
        .onAppear {
            start = .now
            particles = (0..<particleCount).map { _ in
                (angle: Double.random(in: 0..<(2 * .pi)), speed: Double.random(in: 120...320), radius: Double.random(in: 2...6))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    FoamBurst()
        .screenBackground()
}
