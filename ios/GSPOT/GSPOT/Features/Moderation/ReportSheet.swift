import SwiftUI

@Observable @MainActor
final class ReportModel {
    let kind: ReportKind
    let targetId: UUID
    /// The reported photo, so it disappears for the reporter at once.
    let photoPath: String?
    var reason: UserReportReason?
    var note = ""
    private(set) var isSending = false
    private(set) var errorMessage: String?
    private(set) var isSent = false

    private let moderation: any ModerationService
    private let filter: ContentFilter

    init(kind: ReportKind, targetId: UUID, photoPath: String? = nil, moderation: any ModerationService, filter: ContentFilter) {
        self.kind = kind
        self.targetId = targetId
        self.photoPath = photoPath
        self.moderation = moderation
        self.filter = filter
    }

    /// Impersonation only makes sense for people and their photos.
    var reasons: [UserReportReason] {
        [.profile, .avatar].contains(kind) ? UserReportReason.allCases : [.offensive, .spam, .other]
    }

    func reasonTitle(_ reason: UserReportReason) -> String {
        switch (kind, reason) {
        case (.scan, .offensive): "Offensive or not a pint"
        case (.crew, .offensive): "Offensive name or photo"
        case (.plan, .offensive): "Offensive or abusive text"
        default: reason.title
        }
    }

    func send() async {
        guard let reason, !isSending else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do throws(ModerationServiceError) {
            try await moderation.report(kind, targetId: targetId, reason: reason, note: trimmed.isEmpty ? nil : String(trimmed.prefix(500)))
            filter.hide(kind, targetId: targetId, photoPath: photoPath)
            isSent = true
        } catch {
            errorMessage = error.errorDescription
        }
    }
}

/// "Report this split / photo / crew / plan / person": a reason, an optional note, and what happens next.
/// Reports go to the founders (an email and the in-app queue); the item is hidden for the reporter at once.
struct ReportSheet: View {
    @State private var model: ReportModel
    @Environment(\.dismiss) private var dismiss
    /// Called after the report went through and the sheet closed, so the screen can leave hidden content.
    var onReported: () -> Void = {}

    init(model: ReportModel, onReported: @escaping () -> Void = {}) {
        _model = State(initialValue: model)
        self.onReported = onReported
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.isSent {
                    sent
                } else {
                    form
                }
            }
            .navigationTitle(model.isSent ? "" : "Report this \(model.kind.noun)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !model.isSent {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                    }
                }
            }
            .screenBackground()
        }
        .presentationDetents([.large])
        .sensoryFeedback(Haptics.success, trigger: model.isSent) { _, sent in sent }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text("What's wrong with it? A founder looks at every report within 24 hours. They don't see who reported.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: Spacing.xxs) {
                    ForEach(model.reasons) { reason in
                        Button {
                            model.reason = reason
                        } label: {
                            HStack {
                                Text(model.reasonTitle(reason))
                                    .textStyle(.body)
                                    .foregroundStyle(.foam)
                                Spacer()
                                Image(systemName: model.reason == reason ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(model.reason == reason ? Color.gold : Color.foamFaint)
                            }
                            .padding(.horizontal, Spacing.m)
                            .frame(minHeight: 52)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.reason == reason ? .isSelected : [])
                    }
                }
                .sensoryFeedback(Haptics.selection, trigger: model.reason)

                FormField("Anything to add? (optional)") {
                    TextField("What did you see?", text: $model.note, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let error = model.errorMessage {
                    ErrorBanner(message: error) { Task { await model.send() } }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Send report", systemImage: "flag.fill", isLoading: model.isSending) {
                Task { await model.send() }
            }
            .disabled(model.reason == nil && !model.isSending)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.s)
            .background(Color.stout)
        }
    }

    private var sent: some View {
        VStack(spacing: Spacing.l) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(.gold)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.xs) {
                Text("Thanks for telling us")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                Text(model.kind.hiddenNote)
                    .textStyle(.body)
                    .foregroundStyle(.foamMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            PrimaryButton("Done") {
                dismiss()
                onReported()
            }
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.m)
    }
}

#Preview {
    let environment = AppEnvironment.mock()
    Color.stout
        .sheet(isPresented: .constant(true)) {
            ReportSheet(model: ReportModel(
                kind: .scan, targetId: UUID(), moderation: environment.moderation, filter: environment.contentFilter
            ))
        }
        .previewEnvironment(environment)
        .preferredColorScheme(.dark)
}
