import SwiftUI

@Observable @MainActor
final class InviteCodeModel {
    private(set) var code: String
    private(set) var savedCode: String?

    init(prefilledCode: String?) {
        self.code = prefilledCode ?? ""
    }

    var normalizedCode: String? { Validation.normalizedInviteCode(code) }

    var status: FieldStatus {
        if code.isEmpty { return .help("6 characters, from your crew's invite.") }
        if normalizedCode != nil { return .none }
        let length = code.filter { !$0.isWhitespace }.count
        return length < Validation.inviteCodeLength ? .none : .error("That isn't a valid invite code.")
    }

    /// Uppercases as the user types and stops at 6 characters.
    func updateCode(_ raw: String) {
        code = String(raw.uppercased().filter { !$0.isWhitespace }.prefix(Validation.inviteCodeLength))
    }

    /// Joining needs crews (phase 05). Until then the code is kept for later.
    func join() -> String? {
        guard let normalizedCode else { return nil }
        savedCode = normalizedCode
        return normalizedCode
    }
}

/// "Got an invite code?" Optional; prefilled from a `gspot://join/<code>` link.
struct InviteCodeView: View {
    let onSave: (String) -> Void
    let onSkip: () -> Void
    let onDone: () -> Void

    @State private var model: InviteCodeModel
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    init(model: InviteCodeModel, onSave: @escaping (String) -> Void, onSkip: @escaping () -> Void, onDone: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSave = onSave
        self.onSkip = onSkip
        self.onDone = onDone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Image(systemName: "person.3")
                .font(.system(size: iconSize))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foam)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Got an invite code?")
                    .textStyle(.display)
                    .foregroundStyle(.foam)
                Text("If a friend invited you to their crew, enter the code here. No code? Skip this, you can start your own crew later.")
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
            }

            if let savedCode = model.savedCode {
                Card {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Label("Code \(savedCode) saved", systemImage: "checkmark.circle.fill")
                            .textStyle(.headline)
                            .foregroundStyle(.moss)
                        Text("Groups are coming soon. We'll keep your code, so you can join this crew as soon as they land.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                FormField("Invite code", status: model.status) {
                    TextField("XK7P2Q", text: Binding(get: { model.code }, set: { model.updateCode($0) }))
                        .font(.system(.title3, design: .monospaced, weight: .semibold))
                        .tracking(4)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.join)
                        .focused($isFocused)
                        .onSubmit(join)
                }
            }

            Spacer()
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.xl)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.xs) {
                if model.savedCode != nil {
                    PrimaryButton("Continue", action: onDone)
                } else {
                    PrimaryButton("Join crew", action: join)
                        .disabled(model.normalizedCode == nil)
                    Button("Skip", action: onSkip)
                        .textStyle(.headline)
                        .foregroundStyle(.foamMuted)
                        .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.m)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.standard, value: model.savedCode)
        .sensoryFeedback(.success, trigger: model.savedCode) { _, saved in saved != nil }
    }

    private func join() {
        if let code = model.join() {
            isFocused = false
            onSave(code)
        }
    }
}

/// After the profile is created: location primer, then the invite step, then the app.
struct SetupStepsFlowView: View {
    let profile: Profile

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var path: [Step] = []

    private enum Step: Hashable { case invite }

    var body: some View {
        NavigationStack(path: $path) {
            LocationPrimerView(model: LocationPrimerModel(location: environment.location)) {
                path.append(.invite)
            }
            .navigationDestination(for: Step.self) { _ in
                InviteCodeView(
                    model: InviteCodeModel(prefilledCode: session.pendingInviteCode),
                    onSave: { session.savePendingInvite($0) },
                    onSkip: {
                        session.savePendingInvite(nil)
                        session.finishSetup()
                    },
                    onDone: session.finishSetup
                )
            }
        }
        .tint(.foam)
    }
}

#Preview("Empty") {
    NavigationStack {
        InviteCodeView(model: InviteCodeModel(prefilledCode: nil), onSave: { _ in }, onSkip: {}, onDone: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("From link") {
    NavigationStack {
        InviteCodeView(model: InviteCodeModel(prefilledCode: "XK7P2Q"), onSave: { _ in }, onSkip: {}, onDone: {})
    }
    .preferredColorScheme(.dark)
}
