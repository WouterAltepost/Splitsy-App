import SwiftUI

/// "Got an invite code?" Optional; prefilled from a `splitsy://join/<code>` link. Looks the crew up, asks to confirm,
/// then joins, using the same `JoinCrewModel` as the join sheet.
struct InviteCodeView: View {
    let onJoined: (Crew) -> Void
    let onSkip: () -> Void
    let onDone: () -> Void

    @State private var model: JoinCrewModel
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    init(model: JoinCrewModel, onJoined: @escaping (Crew) -> Void, onSkip: @escaping () -> Void, onDone: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onJoined = onJoined
        self.onSkip = onSkip
        self.onDone = onDone
    }

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { buttons }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.phase)
        .task { await model.start() }
        .sensoryFeedback(Haptics.success, trigger: model.phase) { _, phase in
            if case .joined = phase { true } else { false }
        }
        .sensoryFeedback(Haptics.error, trigger: model.shakeTrigger)
        .onChange(of: model.phase) { _, phase in
            if case .joined(let crew) = phase { onJoined(crew) }
        }
    }

    private var content: some View {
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

            switch model.phase {
            case .entering, .checking:
                codeField
            case .confirm(let preview), .joining(let preview):
                VStack(alignment: .leading, spacing: Spacing.s) {
                    CrewInviteCard(preview: preview)
                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .transition(Motion.transition(reduceMotion, .opacity.combined(with: .scale(scale: 0.97))))
            case .joined(let crew):
                Card {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Label("You're in \(crew.emoji) \(crew.name)", systemImage: "checkmark.circle.fill")
                            .textStyle(.headline)
                            .foregroundStyle(.moss)
                        Text("Your crew is waiting in the Groups tab.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .transition(Motion.transition(reduceMotion, .opacity.combined(with: .scale(scale: 0.97))))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Invite code")
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .textCase(.uppercase)
            OneTimeCodeField(
                code: Binding(get: { model.code }, set: { model.updateCode($0) }),
                kind: .inviteCode,
                isError: model.errorMessage != nil,
                shakeTrigger: model.shakeTrigger,
                isFocused: $isFocused
            )
            .disabled(model.phase == .checking)
            Group {
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.circle.fill").foregroundStyle(.ruby)
                } else if model.phase == .checking {
                    Text("Looking up the crew…").foregroundStyle(.foamMuted)
                } else {
                    Text("6 characters, from your crew's invite.").foregroundStyle(.foamMuted)
                }
            }
            .textStyle(.callout)
            .frame(minHeight: 20, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: Spacing.xs) {
            switch model.phase {
            case .joined:
                PrimaryButton("Continue", action: onDone)
            case .confirm(let preview), .joining(let preview):
                PrimaryButton(preview.isMember ? "Continue" : "Join crew", isLoading: model.phase == .joining(preview)) {
                    if preview.isMember { onDone() } else { Task { await model.join() } }
                }
                .disabled(CrewInviteCard(preview: preview).isFull)
                Button("Use another code") {
                    model.editCode()
                    isFocused = true
                }
                .textStyle(.headline)
                .foregroundStyle(.foamMuted)
                .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
            case .entering, .checking:
                PrimaryButton("Find crew", isLoading: model.phase == .checking) {
                    isFocused = false
                    Task { await model.lookUp() }
                }
                .disabled(model.normalizedCode == nil)
                Button("Skip", action: onSkip)
                    .textStyle(.headline)
                    .foregroundStyle(.foamMuted)
                    .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.m)
        .padding(.top, Spacing.s)
        // Opaque, so text scrolled under the button doesn't show through.
        .background(Color.stout)
    }
}

/// After the profile is created: location primer, the invite step, the house rules, then the app.
struct SetupStepsFlowView: View {
    let profile: Profile

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var path: [Step] = []

    private enum Step: Hashable { case invite, houseRules }

    var body: some View {
        NavigationStack(path: $path) {
            LocationPrimerView(model: LocationPrimerModel(location: environment.location)) {
                path.append(.invite)
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .invite:
                    InviteCodeView(
                        model: JoinCrewModel(groups: environment.groups, prefilledCode: session.pendingInviteCode),
                        onJoined: { _ in session.savePendingInvite(nil) },
                        onSkip: {
                            session.savePendingInvite(nil)
                            path.append(.houseRules)
                        },
                        onDone: {
                            session.savePendingInvite(nil)
                            path.append(.houseRules)
                        }
                    )
                case .houseRules:
                    HouseRulesView(onDone: session.finishSetup)
                }
            }
        }
        .tint(.foam)
    }
}

#Preview("Empty") {
    NavigationStack {
        InviteCodeView(model: JoinCrewModel(groups: MockGroupService()), onJoined: { _ in }, onSkip: {}, onDone: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("From link") {
    NavigationStack {
        InviteCodeView(model: JoinCrewModel(groups: MockGroupService(), prefilledCode: "H8KQ3Z"), onJoined: { _ in }, onSkip: {}, onDone: {})
    }
    .preferredColorScheme(.dark)
}
