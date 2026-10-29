import SwiftUI

/// SF Symbol, title, one line of body text and an optional action.
struct EmptyState: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 44

    var body: some View {
        // Centred in the space it's given; scrolls instead of overflowing at large text sizes.
        ViewThatFits(in: .vertical) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView {
                content
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var content: some View {
        VStack(spacing: Spacing.m) {
            Image(systemName: systemImage)
                .font(.system(size: symbolSize))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foamMuted)
                .accessibilityHidden(true)

            VStack(spacing: Spacing.xs) {
                Text(title)
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Text(message)
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
            }
            .multilineTextAlignment(.center)

            if let actionTitle, let action {
                PrimaryButton(actionTitle, action: action)
                    .padding(.top, Spacing.xs)
            }
        }
        .padding(Spacing.xl)
    }
}

#Preview {
    EmptyState(
        systemImage: "person.3",
        title: "Start a crew or join one",
        message: "Crews compete on who splits the G best.",
        actionTitle: "Create crew",
        action: {}
    )
    .screenBackground()
}
