import SwiftUI

/// "Something is happening": a small glass pill with a spinner and what's going on, over a light dim that
/// blocks taps. For actions started from a menu or confirmation dialog, where there's no button to spin.
/// Waits a moment before showing, so instant actions don't flash it.
private struct BusyOverlay: ViewModifier {
    let isBusy: Bool
    let label: String

    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isShown {
                    ZStack {
                        Color.stout.opacity(0.35).ignoresSafeArea()
                        HStack(spacing: Spacing.s) {
                            ProgressView().tint(.foam)
                            Text(label)
                                .textStyle(.headline)
                                .foregroundStyle(.foam)
                        }
                        .padding(.horizontal, Spacing.m)
                        .frame(minHeight: 52)
                        .glassEffect(.regular, in: Capsule())
                    }
                    .transition(.opacity)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .allowsHitTesting(!isBusy)
            .animation(Motion.quick, value: isShown)
            .task(id: isBusy) {
                guard isBusy else {
                    isShown = false
                    return
                }
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { isShown = true }
            }
    }
}

extension View {
    /// Shows a spinner pill with `label` while `isBusy`, and blocks taps underneath.
    func busyOverlay(_ isBusy: Bool, label: String = "Working…") -> some View {
        modifier(BusyOverlay(isBusy: isBusy, label: label))
    }
}

#Preview {
    Color.surface
        .busyOverlay(true, label: "Leaving crew…")
        .preferredColorScheme(.dark)
}
