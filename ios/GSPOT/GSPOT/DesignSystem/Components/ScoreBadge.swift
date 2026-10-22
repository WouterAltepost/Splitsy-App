import SwiftUI

/// A rounded score pill colored by tier. Perfect scores get a gold shimmer (none under Reduce Motion).
struct ScoreBadge: View {
    let score: Int
    let tier: Tier

    var body: some View {
        Text(score, format: .number)
            .textStyle(.scoreSmall)
            .foregroundStyle(.stout)
            .contentTransition(.numericText(value: Double(score)))
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .frame(minWidth: 48)
            .background {
                Capsule()
                    .fill(tier.color)
                    .shimmer(tint: .goldGlow, intensity: 0.9, isActive: tier == .perfect)
            }
            .accessibilityElement()
            .accessibilityLabel("Score \(score), \(tier.label)")
    }
}

/// The tier's name in its color.
struct TierLabel: View {
    let tier: Tier

    var body: some View {
        Text(tier.label)
            .textStyle(.headline)
            .foregroundStyle(tier.color)
    }
}

/// Marks a scan scored without a G on the glass.
struct NoGBadge: View {
    var body: some View {
        Text("No-G")
            .textStyle(.caption)
            .foregroundStyle(.foamMuted)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, 3)
            .overlay { Capsule().strokeBorder(.foamMuted, lineWidth: 1) }
            .accessibilityLabel("No G: scored without a G on the glass")
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.s) {
        ForEach([(100, Tier.perfect), (92, .excellent), (74, .good), (51, .decent), (22, .miss)], id: \.0) { score, tier in
            HStack(spacing: Spacing.s) {
                ScoreBadge(score: score, tier: tier)
                TierLabel(tier: tier)
            }
        }
        NoGBadge()
    }
    .padding(Spacing.screen)
    .screenBackground()
}
