import PhotosUI
import SwiftUI

@Observable @MainActor
final class CreateCrewModel {
    var name = ""
    var emoji = Crew.emojiChoices[0]
    var prize = ""
    var round = RoundChoice(length: .month)
    /// The crew photo, picked before the crew exists; uploaded right after it's created.
    private(set) var photo: UIImage?
    private(set) var isLoadingPhoto = false
    private(set) var isSaving = false
    /// What the save button says while it works: creating, then uploading the photo.
    private(set) var savingStep: String?
    private(set) var errorMessage: String?
    private(set) var created: Crew?

    private let groups: any GroupService
    private let photos: any PhotoService

    init(groups: any GroupService, photos: any PhotoService) {
        self.groups = groups
        self.photos = photos
    }

    var canSave: Bool {
        Validation.isValidCrewName(name) && RoundSettingsFields.isValidPrize(prize) && round.isValid && !isSaving && !isLoadingPhoto
    }

    var nameStatus: FieldStatus {
        let count = Validation.trimmed(name).count
        if count > Validation.crewNameLength.upperBound {
            return .error("Keep it to \(Validation.crewNameLength.upperBound) characters.")
        }
        return .help("\(count)/\(Validation.crewNameLength.upperBound)")
    }

    func usePhoto(from item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        guard let image = await PickedPhoto.image(from: item) else {
            errorMessage = PhotoServiceError.badImage.errorDescription
            return
        }
        errorMessage = nil
        photo = image
    }

    func removePhoto() {
        photo = nil
    }

    func save() async {
        guard canSave else { return }
        isSaving = true
        savingStep = "Creating crew"
        errorMessage = nil
        defer {
            isSaving = false
            savingStep = nil
        }
        let crew: Crew
        do {
            let trimmedPrize = Validation.trimmed(prize)
            crew = try await groups.createCrew(
                name: Validation.trimmed(name), emoji: emoji,
                prizeText: trimmedPrize.isEmpty ? nil : trimmedPrize, roundLength: round.length,
                customDates: round.length == .custom ? round.dates : nil
            )
        } catch {
            errorMessage = error.errorDescription
            return
        }
        // The crew exists now. A failed photo upload doesn't undo it: the owner can add the photo later.
        var result = crew
        if let photo {
            savingStep = "Uploading photo"
            if let path = try? await photos.upload(photo, to: .crewPhotos, folder: crew.id),
               (try? await groups.setPhoto(crewId: crew.id, path: path)) != nil {
                result.photoPath = path
            }
        }
        created = result
    }
}

/// Photo, name, emoji, prize and rounds for a new crew. The creator becomes its owner, and the first round
/// starts right away (or on the custom start date): the crew is its own competition.
struct CreateCrewSheet: View {
    @State var model: CreateCrewModel
    let onCreated: (Crew) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isNameFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 56
    @State private var pickedPhoto: PhotosPickerItem?

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: dynamicTypeSize.isAccessibilitySize ? 4 : 6)
    }

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    photoHeader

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
                        Text("Shown in lists, and on the crew page when there's no photo.")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                    }

                    RoundSettingsFields(prize: $model.prize, round: $model.round)

                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(model.savingStep ?? "Create crew", isLoading: model.isSaving) {
                    isNameFocused = false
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
                        .disabled(model.isSaving)
                }
            }
        }
        .presentationBackground(Color.stout)
        .interactiveDismissDisabled(model.isSaving)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            Task { await model.usePhoto(from: item) }
        }
        .sensoryFeedback(Haptics.success, trigger: model.created) { _, created in created != nil }
        .onChange(of: model.created) { _, crew in
            if let crew { onCreated(crew) }
        }
    }

    /// The crew photo as it will sit across the top of the crew page, or the emoji on a glow without one.
    private var photoHeader: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return Color.surface
            .frame(maxWidth: .infinity)
            .frame(height: 176)
            .overlay {
                if let photo = model.photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    ZStack {
                        RadialGradient(
                            colors: [Color.gold.opacity(0.18), .clear],
                            center: .center, startRadius: 0, endRadius: 160
                        )
                        Text(model.emoji)
                            .font(.system(size: emojiSize))
                            .contentTransition(.interpolate)
                    }
                    .transition(.opacity)
                }
            }
            .overlay {
                if model.isLoadingPhoto {
                    ProgressView()
                        .tint(.foam)
                        .padding(Spacing.s)
                        .glassEffect(.regular, in: Circle())
                }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: Spacing.xs) {
                    if model.photo != nil {
                        Button {
                            withAnimation(Motion.quick) { model.removePhoto() }
                        } label: {
                            Image(systemName: "trash")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.foam)
                                .frame(width: 40, height: 40)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("Remove crew photo")
                    }
                    let pickerTitle = model.photo == nil ? "Add crew photo" : "Change photo"
                    let pickerPadding = Spacing.s
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        PickerLabel(title: pickerTitle, systemImage: "camera.fill", horizontalPadding: pickerPadding)
                    }
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .padding(Spacing.s)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.hairline, lineWidth: 1) }
            .animation(Motion.quick, value: model.photo)
            .accessibilityElement(children: .contain)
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
            CreateCrewSheet(model: CreateCrewModel(groups: MockGroupService(), photos: MockPhotoService())) { _ in }
        }
        .preferredColorScheme(.dark)
}
