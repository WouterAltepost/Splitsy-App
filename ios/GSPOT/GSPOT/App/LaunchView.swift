import SwiftUI

/// The loading screen. It takes over from the system launch screen, which draws the same pint
/// (`LaunchMark`, rendered from `PintMark` at `markWidth`) in the exact centre, so the hand-off is seamless.
/// Then the wordmark fades in and the head keeps settling onto the gold line until the app is ready.
struct LaunchView: View {
    var errorMessage: String?
    var retry: (() -> Void)?

    /// Must match the width `LaunchMark` was rendered at.
    static let markWidth: CGFloat = 72

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var boundary = PintMark.target
    @State private var showsWordmark = false
    @State private var showsProgress = false

    private var markHeight: CGFloat { Self.markWidth / TulipGlass.aspectRatio }

    var body: some View {
        let wordmarkOffset = markHeight / 2 + Spacing.l
        return ZStack {
            Color.stout.ignoresSafeArea()

            // Centred on the whole screen, safe areas ignored, exactly like the system launch image.
            PintMark(boundary: boundary)
                .frame(width: Self.markWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()

            // The wordmark's top sits just under the centred mark.
            Color.clear
                .overlay(alignment: .center) {
                    VStack(spacing: Spacing.m) {
                        Text("GSPOT")
                            .textStyle(.title)
                            .tracking(4)
                            .foregroundStyle(.foam)
                            .opacity(showsWordmark ? 1 : 0)
                            .offset(y: showsWordmark || reduceMotion ? 0 : 6)
                        if errorMessage == nil {
                            ProgressView()
                                .tint(.foamMuted)
                                .opacity(showsProgress ? 1 : 0)
                        }
                    }
                    .alignmentGuide(VerticalAlignment.center) { d in d[.top] - wordmarkOffset }
                }
                .ignoresSafeArea()

            if let errorMessage {
                VStack(spacing: Spacing.s) {
                    Spacer()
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(errorMessage == nil ? "GSPOT is loading" : "GSPOT couldn't load your profile")
        .task { await play() }
    }

    private func play() async {
        withAnimation(Motion.standard.delay(0.1)) { showsWordmark = true }
        // A spinner only if loading takes a while.
        withAnimation(Motion.fade.delay(1.0)) { showsProgress = true }
        guard !reduceMotion else { return }
        // The head lifts and settles back onto the line, over and over: the pint is still settling.
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
            boundary = 0.26
        }
    }
}

#Preview("Launching") {
    LaunchView()
}

#Preview("Failed") {
    LaunchView(errorMessage: "You're offline. Check your connection and try again.") {}
}
