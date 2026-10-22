import SwiftUI

/// Shown once, on the first scan, before iOS asks for the camera.
struct CameraPrimerView: View {
    let onContinue: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Spacer()
            Image(systemName: "camera.viewfinder")
                .font(.system(size: iconSize))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foam)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Photograph your pint")
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                Text("GSPOT measures where the line sits on the G. Get the whole glass in frame, straight on, after your first sip.")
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

            Spacer()
            PrimaryButton("Allow camera", systemImage: "camera.fill", action: onContinue)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.xxl)
        .padding(.bottom, Spacing.m)
        .screenBackground()
    }
}

#Preview {
    CameraPrimerView {}
        .preferredColorScheme(.dark)
}
