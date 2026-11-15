import SwiftUI

/// An inline error with an optional Retry button. Plays the error haptic when it appears. With an async retry,
/// the button turns into a spinner until the retry finishes.
struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    private var asyncRetry: (() async -> Void)?

    @State private var hasAppeared = false
    @State private var isRetrying = false

    init(message: String, retry: (() -> Void)? = nil) {
        self.message = message
        self.retry = retry
    }

    init(message: String, retry: @escaping () async -> Void) {
        self.message = message
        self.asyncRetry = retry
    }

    private var hasRetry: Bool { retry != nil || asyncRetry != nil }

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

            if hasRetry {
                Button {
                    if let retry { retry() }
                    if let asyncRetry {
                        Task {
                            isRetrying = true
                            await asyncRetry()
                            isRetrying = false
                        }
                    }
                } label: {
                    ZStack {
                        Text("Retry").opacity(isRetrying ? 0 : 1)
                        if isRetrying { ProgressView().tint(.foam) }
                    }
                }
                .textStyle(.headline)
                .foregroundStyle(.foam)
                .frame(minWidth: Spacing.minTouchTarget, minHeight: Spacing.minTouchTarget)
                .disabled(isRetrying)
                .accessibilityLabel(isRetrying ? "Retrying" : "Retry")
            }
        }
        .padding(.leading, Spacing.m)
        .padding(.trailing, hasRetry ? Spacing.xs : Spacing.m)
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
