import SwiftUI

/// Standard container: surface fill, hairline stroke, radius 20. No shadows on dark backgrounds.
struct Card<Content: View>: View {
    var padding: CGFloat = Spacing.m
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(.hairline, lineWidth: 1)
            }
    }
}

#Preview {
    Card {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("October Split-off").textStyle(.title).foregroundStyle(.foam)
            Text("Loser buys the first round").textStyle(.callout).foregroundStyle(.foamMuted)
        }
    }
    .padding(Spacing.screen)
    .screenBackground()
}
