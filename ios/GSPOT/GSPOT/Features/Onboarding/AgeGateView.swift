import SwiftUI

@Observable @MainActor
final class AgeGateModel {
    /// Starts at today, which is never 18+, so the user has to pick their own date.
    var birthDate: Date = .now {
        didSet { hasPicked = true }
    }
    private(set) var hasPicked = false

    /// The date of birth is only used for this check, then dropped. It is never stored or sent.
    func isAdult(now: Date = .now) -> Bool {
        Validation.isAdult(birthDate: birthDate, now: now)
    }
}

/// "Are you 18 or older?" Blocks under-18s; for adults only the fact is kept, never the date.
struct AgeGateView: View {
    let onAdult: () -> Void
    let onUnderage: () -> Void

    @State private var model = AgeGateModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Are you 18 or older?")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Splitsy is for adults. Pick your date of birth. We only keep that you're 18+, never the date itself.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                DatePicker(
                    "Date of birth",
                    selection: $model.birthDate,
                    in: ...Date.now,
                    displayedComponents: .date
                )
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(.hairline, lineWidth: 1)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Continue") {
                model.isAdult() ? onAdult() : onUnderage()
            }
            .disabled(!model.hasPicked)
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.m)
            .padding(.top, Spacing.s)
            // Opaque, so text scrolled under the button doesn't show through.
            .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shown instead of onboarding once someone has picked an under-18 date on this device.
struct AgeBlockedView: View {
    var onSignOut: (() -> Void)?

    var body: some View {
        VStack(spacing: Spacing.l) {
            EmptyState(
                systemImage: "hand.raised",
                title: "Come back when you're 18",
                message: "Splitsy is only for adults. Thanks for being honest."
            )
            if let onSignOut {
                SecondaryButton("Sign out", action: onSignOut)
                    .padding(.horizontal, Spacing.screen)
                    .padding(.bottom, Spacing.m)
            }
        }
        .screenBackground()
    }
}

#Preview("Age gate") {
    NavigationStack {
        AgeGateView(onAdult: {}, onUnderage: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Blocked") {
    AgeBlockedView()
        .preferredColorScheme(.dark)
}
