import SwiftUI

/// Shown once, on the first scan, before iOS asks for the camera.
struct CameraPrimerView: View {
    let onContinue: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: iconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foam)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Photograph your pint")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Splitsy measures where the line sits on the G. Get the whole glass in frame, straight on, after your first sip.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                VStack(alignment: .leading, spacing: Spacing.s) {
                    Label("Live camera only, one scan per pint", systemImage: "camera")
                    Label("Your crew can see the photos you score", systemImage: "person.3")
                }
                .textStyle(.callout)
                .foregroundStyle(.foam)
                .symbolRenderingMode(.hierarchical)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xxl)
        }
        // Centred while it fits, scrolls at large text sizes.
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Allow camera", systemImage: "camera.fill", action: onContinue)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .padding(.top, Spacing.s)
                // Opaque, so text scrolled under the button doesn't show through.
                .background(Color.stout)
        }
        .screenBackground()
    }
}

#Preview {
    CameraPrimerView {}
        .preferredColorScheme(.dark)
}
