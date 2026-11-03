import SwiftUI

/// Code → preview → join. Shared by the join sheet, `splitsy://join/<code>` links and the onboarding invite step.
@Observable @MainActor
final class JoinCrewModel {
    enum Phase: Equatable {
        case entering
        case checking
        case confirm(CrewPreview)
        case joining(CrewPreview)
        case joined(Crew)
    }

    private(set) var phase: Phase = .entering
    private(set) var code: String
    private(set) var errorMessage: String?
    /// Bumped on a failed lookup, to shake the code boxes.
    private(set) var shakeTrigger = 0

    private let groups: any GroupService
    private var lookupTask: Task<Void, Never>?

    init(groups: any GroupService, prefilledCode: String? = nil) {
        self.groups = groups
        self.code = prefilledCode.map(Validation.sanitizedInviteInput) ?? ""
        if normalizedCode != nil { phase = .checking }
    }

    var normalizedCode: String? { Validation.normalizedInviteCode(code) }

    var isBusy: Bool {
        switch phase {
        case .checking, .joining: true
        default: false
        }
    }

    /// Call from the view's `.task`: looks up a prefilled code straight away.
    func start() async {
        if phase == .checking { await lookUp() }
    }

    /// Sanitizes as the user types or pastes, and looks the code up once all 6 characters are in.
    func updateCode(_ raw: String) {
        let sanitized = Validation.sanitizedInviteInput(raw)
        guard sanitized != code else { return }
        code = sanitized
        errorMessage = nil
        if normalizedCode != nil {
            lookupTask?.cancel()
            lookupTask = Task { await lookUp() }
        }
    }

    func lookUp() async {
        guard let normalizedCode else { return }
        phase = .checking
        errorMessage = nil
        do {
            if let preview = try await groups.preview(code: normalizedCode) {
                guard !Task.isCancelled else { return }
                phase = .confirm(preview)
            } else {
                fail(GroupServiceError.invalidCode.errorDescription)
            }
        } catch {
            fail(error.errorDescription)
        }
    }

    func join() async {
        guard case .confirm(let preview) = phase, let normalizedCode else { return }
        phase = .joining(preview)
        do {
            phase = .joined(try await groups.join(code: normalizedCode))
        } catch {
            phase = .confirm(preview)
            errorMessage = error.errorDescription
        }
    }

    /// "Use another code": back to the boxes, cleared.
    func editCode() {
        lookupTask?.cancel()
        code = ""
        errorMessage = nil
        phase = .entering
    }

    private func fail(_ message: String?) {
        phase = .entering
        errorMessage = message ?? "Something went wrong. Try again."
        shakeTrigger += 1
    }
}

/// "Join <emoji> <name>? 5 members". The preview half of the join flow.
struct CrewInviteCard: View {
    let preview: CrewPreview

    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 44

    var body: some View {
        Card {
            HStack(spacing: Spacing.m) {
                Text(preview.emoji)
                    .font(.system(size: emojiSize))
                    .frame(width: emojiSize * 1.6, height: emojiSize * 1.6)
                    .background(Color.surfaceRaised, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title)
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    Text(subtitle)
                        .textStyle(.callout)
                        .foregroundStyle(isFull ? .ruby : .foamMuted)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    var isFull: Bool { !preview.isMember && preview.memberCount >= Crew.maxMembers }

    private var title: String {
        preview.isMember ? "You're already in \(preview.name)" : "Join \(preview.name)?"
    }

    private var subtitle: String {
        if isFull { return GroupServiceError.crewFull.errorDescription ?? "" }
        return preview.memberCount == 1 ? "1 member" : "\(preview.memberCount) members"
    }
}

/// The join sheet: 6 code boxes (paste works), then a confirmation. With a prefilled code it opens on the confirmation.
struct JoinCrewSheet: View {
    @State var model: JoinCrewModel
    let onJoined: (Crew) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isCodeFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    switch model.phase {
                    case .entering, .checking:
                        codeEntry
                    case .confirm(let preview), .joining(let preview):
                        confirmation(preview)
                    case .joined:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.m)
                .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.phase)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screenBackground()
            .navigationTitle("Join a crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Color.stout)
        .task { await model.start() }
        .sensoryFeedback(Haptics.success, trigger: model.phase) { _, phase in
            if case .joined = phase { true } else { false }
        }
        .onChange(of: model.phase) { _, phase in
            if case .joined(let crew) = phase { onJoined(crew) }
        }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Enter the 6-character code from your crew's invite.")
                .textStyle(.body)
                .foregroundStyle(.foamMuted)

            OneTimeCodeField(
                code: Binding(get: { model.code }, set: { model.updateCode($0) }),
                kind: .inviteCode,
                isError: model.errorMessage != nil,
                shakeTrigger: model.shakeTrigger,
                isFocused: $isCodeFocused
            )
            .disabled(model.phase == .checking)
            .sensoryFeedback(Haptics.error, trigger: model.shakeTrigger)

            statusLayout {
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.circle.fill")
                        .textStyle(.callout)
                        .foregroundStyle(.ruby)
                } else if model.phase == .checking {
                    HStack(spacing: Spacing.xs) {
                        ProgressView().controlSize(.small).tint(.foamMuted)
                        Text("Looking up the crew…")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first { model.updateCode(first) }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .tint(.surfaceRaised)
            }
            .frame(minHeight: Spacing.minTouchTarget)
        }
        .onAppear { isCodeFocused = model.phase == .entering }
    }

    /// The status line sits beside the Paste button, or above it at accessibility sizes.
    private var statusLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout())
    }

    private func confirmation(_ preview: CrewPreview) -> some View {
        let card = CrewInviteCard(preview: preview)
        return VStack(alignment: .leading, spacing: Spacing.m) {
            card
            if let message = model.errorMessage {
                ErrorBanner(message: message)
            }
            PrimaryButton(preview.isMember ? "Open crew" : "Join crew", isLoading: model.phase == .joining(preview)) {
                Task { await model.join() }
            }
            .disabled(card.isFull)
            Button("Use another code") {
                model.editCode()
                isCodeFocused = true
            }
            .textStyle(.headline)
            .foregroundStyle(.foamMuted)
            .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
        }
        .transition(Motion.transition(reduceMotion, .opacity.combined(with: .scale(scale: 0.97))))
    }
}

#Preview("Enter code") {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            JoinCrewSheet(model: JoinCrewModel(groups: MockGroupService())) { _ in }
        }
        .preferredColorScheme(.dark)
}

#Preview("From link") {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            JoinCrewSheet(model: JoinCrewModel(groups: MockGroupService(), prefilledCode: "H8KQ3Z")) { _ in }
        }
        .preferredColorScheme(.dark)
}
