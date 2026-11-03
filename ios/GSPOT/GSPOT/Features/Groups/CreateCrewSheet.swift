import SwiftUI

@Observable @MainActor
final class CreateCrewModel {
    var name = ""
    var emoji = Crew.emojiChoices[0]
    var prize = ""
    var roundLength = RoundLength.month
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private(set) var created: Crew?

    private let groups: any GroupService

    init(groups: any GroupService) {
        self.groups = groups
    }

    var canSave: Bool { Validation.isValidCrewName(name) && RoundSettingsFields.isValidPrize(prize) && !isSaving }

    var nameStatus: FieldStatus {
        let count = Validation.trimmed(name).count
        if count > Validation.crewNameLength.upperBound {
            return .error("Keep it to \(Validation.crewNameLength.upperBound) characters.")
        }
        return .help("\(count)/\(Validation.crewNameLength.upperBound)")
    }

    func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let trimmedPrize = Validation.trimmed(prize)
            created = try await groups.createCrew(
                name: Validation.trimmed(name), emoji: emoji,
                prizeText: trimmedPrize.isEmpty ? nil : trimmedPrize, roundLength: roundLength
            )
        } catch {
            errorMessage = error.errorDescription
        }
    }
}

/// Name, emoji, prize and round length for a new crew. The creator becomes its owner, and round 1 starts
/// right away: the crew is its own competition.
struct CreateCrewSheet: View {
    @State var model: CreateCrewModel
    let onCreated: (Crew) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isNameFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 64
    @ScaledMetric(relativeTo: .largeTitle) private var emojiCircle: CGFloat = 112

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: dynamicTypeSize.isAccessibilitySize ? 4 : 6)
    }

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    Text(model.emoji)
                        .font(.system(size: emojiSize))
                        .frame(width: emojiCircle, height: emojiCircle)
                        .background(Color.surfaceRaised, in: Circle())
                        .frame(maxWidth: .infinity)
                        .contentTransition(.interpolate)
                        .accessibilityHidden(true)

                    FormField("Crew name", status: model.nameStatus) {
                        TextField("Thursday Club", text: $model.name)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .focused($isNameFocused)
                    }

                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Emoji")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .textCase(.uppercase)
                        LazyVGrid(columns: columns, spacing: Spacing.xs) {
                            ForEach(Crew.emojiChoices, id: \.self) { choice in
                                emojiButton(choice)
                            }
                        }
                    }

                    RoundSettingsFields(prize: $model.prize, roundLength: $model.roundLength)

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton("Create crew", isLoading: model.isSaving) {
                    Task { await model.save() }
                }
                .disabled(!model.canSave)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.s)
                .background(Color.stout)
            }
            .screenBackground()
            .navigationTitle("New crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.stout)
        .onAppear { isNameFocused = true }
        .sensoryFeedback(Haptics.success, trigger: model.created) { _, created in created != nil }
        .onChange(of: model.created) { _, crew in
            if let crew { onCreated(crew) }
        }
    }

    private func emojiButton(_ choice: String) -> some View {
        let isSelected = model.emoji == choice
        return Button {
            withAnimation(Motion.quick) { model.emoji = choice }
        } label: {
            Text(choice)
                .font(.title2)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isSelected ? Color.surfaceRaised : Color.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(isSelected ? Color.foam : Color.hairline, lineWidth: isSelected ? 1.5 : 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(Haptics.selection, trigger: isSelected) { _, selected in selected }
    }
}

#Preview {
    Color.stout
        .sheet(isPresented: .constant(true)) {
            CreateCrewSheet(model: CreateCrewModel(groups: MockGroupService())) { _ in }
        }
        .preferredColorScheme(.dark)
}
