import SwiftUI

/// Shown while the stored session is restored, so the wrong screen never flashes.
/// Same background as the system launch screen, so the hand-off is seamless.
struct LaunchView: View {
    var errorMessage: String?
    var retry: (() -> Void)?

    @State private var isVisible = false

    var body: some View {
        VStack(spacing: Spacing.l) {
            Spacer()
            PintMark()
                .frame(width: 64)
            Text("GSPOT")
                .textStyle(.title)
                .tracking(4)
                .foregroundStyle(.foam)
            Spacer()

            if let errorMessage {
                VStack(spacing: Spacing.s) {
                    Text("Couldn't load your profile")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    ErrorBanner(message: errorMessage, retry: retry)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.xl)
                .transition(.opacity)
            }
        }
        // Fades in only if restoring takes a moment; a fast restore never shows the mark at all.
        .opacity(isVisible ? 1 : 0)
        .animation(Motion.standard.delay(0.15), value: isVisible)
        .onAppear { isVisible = true }
        .screenBackground()
    }
}

#Preview("Launching") {
    LaunchView()
}

#Preview("Failed") {
    LaunchView(errorMessage: "You're offline. Check your connection and try again.") {}
}
