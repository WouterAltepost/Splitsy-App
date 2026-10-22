import SwiftUI

/// An inline error with an optional Retry button. Plays the error haptic when it appears.
struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?

    @State private var hasAppeared = false

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.ruby)
                .accessibilityHidden(true)

            Text(message)
                .textStyle(.callout)
                .foregroundStyle(.foam)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let retry {
                Button("Retry", action: retry)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .frame(minWidth: Spacing.minTouchTarget, minHeight: Spacing.minTouchTarget)
            }
        }
        .padding(.leading, Spacing.m)
        .padding(.trailing, retry == nil ? Spacing.m : Spacing.xs)
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Spacing.minTouchTarget + Spacing.xs)
        .background(Color.ruby.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                .strokeBorder(Color.ruby.opacity(0.4), lineWidth: 1)
        }
        .sensoryFeedback(Haptics.error, trigger: hasAppeared) { _, appeared in appeared }
        .onAppear { hasAppeared = true }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        ErrorBanner(message: "Couldn't load your crews.") {}
        ErrorBanner(message: "You're offline.")
    }
    .padding(Spacing.screen)
    .screenBackground()
}
