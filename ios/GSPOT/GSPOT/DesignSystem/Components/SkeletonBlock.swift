import SwiftUI

/// A loading placeholder in the shape of the content to come.
/// Shimmers normally; under Reduce Motion it gently fades instead.
struct SkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat = 16
    var cornerRadius: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.surfaceRaised)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .shimmer(tint: .foam, intensity: 0.08, period: 1.6)
            .opacity(reduceMotion && isDimmed ? 0.5 : 1)
            .onAppear {
                guard reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    isDimmed = true
                }
            }
            .accessibilityHidden(true)
    }
}

#Preview {
    Card {
        HStack(spacing: Spacing.s) {
            SkeletonBlock(width: 44, height: 44, cornerRadius: 22)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                SkeletonBlock(width: 160)
                SkeletonBlock(width: 100, height: 12)
            }
        }
    }
    .padding(Spacing.screen)
    .screenBackground()
}
