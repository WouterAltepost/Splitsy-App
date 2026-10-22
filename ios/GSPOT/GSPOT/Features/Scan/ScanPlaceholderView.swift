import SwiftUI

/// Full-screen placeholder for the scanner until phase 04.
struct ScanPlaceholderView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        EmptyState(
            systemImage: "camera.viewfinder",
            title: "Scanner coming soon",
            message: "Soon you'll photograph your pint here and see how well you split the G."
        )
        .screenBackground()
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.foam)
                    .frame(width: Spacing.minTouchTarget, height: Spacing.minTouchTarget)
            }
            .glassEffect(.regular.interactive(), in: Circle())
            .padding(Spacing.screen)
            .accessibilityLabel("Close scanner")
        }
    }
}

#Preview {
    ScanPlaceholderView()
        .previewEnvironment()
}
