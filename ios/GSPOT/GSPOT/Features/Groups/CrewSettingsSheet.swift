import SwiftUI

/// The prize and round length of a crew, for the owner. A new length applies from the next round; a new prize
/// also shows on the running one.
@Observable @MainActor
final class CrewSettingsModel {
    var prize: String
    var roundLength: RoundLength
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private(set) var didSave = false

    let crew: Crew
    private let groups: any GroupService

    init(crew: Crew, groups: any GroupService) {
        self.crew = crew
        self.groups = groups
        prize = crew.prizeText ?? ""
        roundLength = crew.roundLength
    }

    var canSave: Bool { RoundSettingsFields.isValidPrize(prize) && hasChanges && !isSaving }

    private var hasChanges: Bool {
        Validation.trimmed(prize) != (crew.prizeText ?? "") || roundLength != crew.roundLength
    }

    func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let trimmed = Validation.trimmed(prize)
            try await groups.updateSettings(crewId: crew.id, prizeText: trimmed.isEmpty ? nil : trimmed, roundLength: roundLength)
            didSave = true
        } catch {
            errorMessage = error.errorDescription
        }
    }
}

struct CrewSettingsSheet: View {
    @State var model: CrewSettingsModel
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    Text("Your crew plays back-to-back rounds. When a round ends, its winner is crowned and the next one starts straight away.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)

                    RoundSettingsFields(prize: $model.prize, roundLength: $model.roundLength)

                    if model.roundLength != model.crew.roundLength {
                        Label("The running round keeps its end date. Rounds of \(model.roundLength.label) start with the next one.", systemImage: "info.circle")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .symbolRenderingMode(.hierarchical)
                    }

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton("Save", isLoading: model.isSaving) {
                    Task { await model.save() }
                }
                .disabled(!model.canSave)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.s)
                .background(Color.stout)
            }
            .screenBackground()
            .navigationTitle("Prize and rounds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.stout)
        .sensoryFeedback(Haptics.success, trigger: model.didSave) { _, saved in saved }
        .onChange(of: model.didSave) { _, saved in
            if saved { onSaved() }
        }
    }
}

/// The prize (optional) and the round length, shared by the create and settings sheets.
struct RoundSettingsFields: View {
    @Binding var prize: String
    @Binding var roundLength: RoundLength

    static let prizeLimit = 140

    static func isValidPrize(_ prize: String) -> Bool {
        Validation.trimmed(prize).count <= prizeLimit
    }

    private var prizeStatus: FieldStatus {
        let count = Validation.trimmed(prize).count
        if count > Self.prizeLimit { return .error("Keep it to \(Self.prizeLimit) characters.") }
        return .help(count == 0 ? "Optional. Without one, it's for bragging rights." : "\(count)/\(Self.prizeLimit)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            FormField("Prize", status: prizeStatus) {
                TextField("Loser buys the crisps", text: $prize, axis: .vertical)
                    .lineLimit(1...3)
                    .textInputAutocapitalization(.sentences)
            }

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Round length")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .textCase(.uppercase)
                Picker("Round length", selection: $roundLength) {
                    ForEach(RoundLength.allCases, id: \.self) { length in
                        Text(length.label).tag(length)
                    }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(Haptics.selection, trigger: roundLength)
                Text(rulesLine)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
            }
        }
    }

    /// The scoring rules that come with the length, so nobody is surprised by them later.
    private var rulesLine: String {
        let nights = roundLength.minNights == 1 ? "1 night" : "\(roundLength.minNights) nights"
        return "Your best \(roundLength.topN) nights count. \(nights) at a bar to qualify."
    }
}

#Preview {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            CrewSettingsSheet(model: CrewSettingsModel(crew: .sample, groups: MockGroupService())) {}
        }
        .preferredColorScheme(.dark)
}
