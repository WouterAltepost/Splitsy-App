import SwiftUI

/// The last onboarding step: the house rules, starting with "One scan per pint" (SPEC 5.6).
struct HouseRulesView: View {
    let onDone: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Image(systemName: "hand.raised")
                    .font(.system(size: iconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foam)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("House rules")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                        .accessibilityAddTraits(.isHeader)
                    Text("A few things every crew agrees on.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                VStack(alignment: .leading, spacing: Spacing.m) {
                    PrimerReason(
                        systemImage: "1.circle",
                        title: "One scan per pint",
                        message: "Scan each pint once, after the first sip. A retake is for a blurry photo, not a second chance."
                    )
                    PrimerReason(
                        systemImage: "eye",
                        title: "Your crew sees every scan",
                        message: "Scan photos are shared with your crews, so keep it honest."
                    )
                    PrimerReason(
                        systemImage: "heart",
                        title: "Take your time",
                        message: "Each split scores on how close you get to the G. There's no prize for speed. Enjoy responsibly."
                    )
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xl)
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Got it", action: onDone)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .padding(.top, Spacing.s)
                // Opaque, so text scrolled under the button doesn't show through.
                .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }
}

#Preview {
    NavigationStack {
        HouseRulesView {}
    }
    .preferredColorScheme(.dark)
}
