import SwiftUI

extension View {
    /// A highlight band that sweeps across the view, then rests. Skipped entirely under Reduce Motion.
    func shimmer(tint: Color = .white, intensity: Double = 0.35, period: Double = 2.4, isActive: Bool = true) -> some View {
        modifier(ShimmerModifier(tint: tint, intensity: intensity, period: period, isActive: isActive))
    }
}

private struct ShimmerModifier: ViewModifier {
    let tint: Color
    let intensity: Double
    let period: Double
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if isActive && !reduceMotion {
                TimelineView(.animation) { context in
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        let band = max(width * 0.5, 24)
                        let phase = context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: period) / period
                        // Sweep during the first 45% of the period, rest for the remainder.
                        let sweep = min(phase / 0.45, 1)

                        LinearGradient(
                            colors: [tint.opacity(0), tint.opacity(intensity), tint.opacity(0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: band)
                        .offset(x: -band + sweep * (width + band))
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

#Preview {
    Capsule()
        .fill(.gold)
        .frame(width: 120, height: 36)
        .shimmer(tint: .goldGlow, intensity: 0.9)
        .padding()
        .screenBackground()
}
