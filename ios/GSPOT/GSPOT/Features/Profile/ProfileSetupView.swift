import PhotosUI
import SwiftUI

@Observable @MainActor
final class ProfileSetupModel {
    enum UsernameState: Equatable {
        case empty
        case tooShort
        case invalid(String)
        case checking
        case available
        case taken
        case checkFailed(String)

        /// Shown as a red field error. "Too short" is only a hint while typing.
        var isError: Bool {
            switch self {
            case .invalid, .taken, .checkFailed: true
            case .empty, .tooShort, .checking, .available: false
            }
        }
    }

    static let debounce: Duration = .milliseconds(400)

    private(set) var username = ""
    var displayName = "" {
        didSet { if displayName != oldValue { saveError = nil } }
    }
    var avatarColor: AvatarColor
    private(set) var usernameState: UsernameState = .empty

    /// New profiles: a photo, or the default (initials on a colour picked for them). Asked before Continue.
    enum PhotoChoice: Equatable { case photo, initials }
    private(set) var photoChoice: PhotoChoice?
    private(set) var photo: UIImage?
    private(set) var isLoadingPhoto = false
    private(set) var photoError: String?
    private(set) var isSaving = false
    private(set) var saveError: String?

    /// Creating a new profile, or editing an existing one (Settings > Edit profile).
    enum Mode {
        case create(userId: UUID, ageConfirmedAt: Date)
        case edit(Profile)
    }

    let mode: Mode
    private let profiles: any ProfileService
    private let photos: (any PhotoService)?
    private var checkTask: Task<Void, Never>?

    init(userId: UUID, ageConfirmedAt: Date, profiles: any ProfileService, photos: any PhotoService,
         avatarColor: AvatarColor = AvatarColor.allCases.randomElement()!, displayName: String = "") {
        self.mode = .create(userId: userId, ageConfirmedAt: ageConfirmedAt)
        self.profiles = profiles
        self.photos = photos
        self.avatarColor = avatarColor
        self.displayName = displayName
    }

    /// Starts from the current profile; the user's own username counts as available.
    init(editing profile: Profile, profiles: any ProfileService) {
        self.mode = .edit(profile)
        self.profiles = profiles
        self.photos = nil
        self.avatarColor = profile.avatarColor
        self.username = profile.username
        self.displayName = profile.displayName
        self.usernameState = .available
    }

    var isEditing: Bool {
        if case .edit = mode { true } else { false }
    }

    var canSave: Bool {
        usernameState == .available && Validation.isValidDisplayName(displayName) && !isSaving && hasChanges
            && (isEditing || photoChoice != nil) && !isLoadingPhoto
    }

    /// A picked photo waiting in the cropper (feedback round 7).
    var cropRequest: CropRequest?

    /// Reads the picked photo and opens the cropper; the framed photo is uploaded once the profile exists.
    func usePhoto(from item: PhotosPickerItem) async {
        isLoadingPhoto = true
        photoError = nil
        defer { isLoadingPhoto = false }
        guard let image = await PickedPhoto.image(from: item) else {
            photoError = PhotoServiceError.badImage.errorDescription ?? "That photo can't be used. Try another one."
            return
        }
        cropRequest = CropRequest(image: image)
    }

    func useCroppedPhoto(_ image: UIImage) {
        photo = image
        photoChoice = .photo
    }

    /// No photo: the avatar shows the initials on the colour picked for this profile.
    func useInitials() {
        photo = nil
        photoError = nil
        photoChoice = .initials
    }

    /// Only the fields that differ from the current profile; always everything when creating.
    private var update: ProfileUpdate {
        guard case .edit(let profile) = mode else { return ProfileUpdate() }
        let name = Validation.normalizedDisplayName(displayName)
        return ProfileUpdate(
            username: username == profile.username ? nil : username,
            displayName: name == profile.displayName ? nil : name,
            avatarColor: avatarColor == profile.avatarColor ? nil : avatarColor
        )
    }

    private var hasChanges: Bool {
        !isEditing || !update.isEmpty
    }

    /// What the avatar preview shows while the user is typing.
    var previewName: String {
        let name = Validation.normalizedDisplayName(displayName)
        return name.isEmpty ? username : name
    }

    /// Lowercases as the user types and checks availability once they pause.
    func updateUsername(_ raw: String) {
        let normalized = Validation.normalizedUsername(raw)
        guard normalized != username else { return }
        username = normalized
        saveError = nil
        checkTask?.cancel()

        if normalized.isEmpty {
            usernameState = .empty
            return
        }
        if case .edit(let profile) = mode, normalized == profile.username {
            usernameState = .available
            return
        }
        switch Validation.usernameProblem(normalized) {
        case .tooShort:
            usernameState = .tooShort
            return
        case .tooLong:
            usernameState = .invalid("20 characters at most.")
            return
        case .invalidCharacters:
            usernameState = .invalid("Only a–z, 0–9 and _.")
            return
        case nil:
            break
        }

        usernameState = .checking
        checkTask = Task {
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            await check(normalized)
        }
    }

    func retryUsernameCheck() {
        let current = username
        username = ""
        updateUsername(current)
    }

    private func check(_ name: String) async {
        do {
            let available = try await profiles.isUsernameAvailable(name)
            guard !Task.isCancelled, name == username else { return }
            usernameState = available ? .available : .taken
        } catch {
            guard !Task.isCancelled, name == username else { return }
            usernameState = .checkFailed(error.errorDescription ?? "Couldn't check that username.")
        }
    }

    /// Creates or updates the profile. Returns it on success.
    func save() async -> Profile? {
        guard canSave else { return nil }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            switch mode {
            case .create(let userId, let ageConfirmedAt):
                let created = try await profiles.createProfile(NewProfile(
                    id: userId,
                    username: username,
                    displayName: Validation.normalizedDisplayName(displayName),
                    avatarColor: avatarColor,
                    ageConfirmedAt: ageConfirmedAt
                ))
                // "By continuing you agree…" sits on this screen. If recording it fails, the terms screen shows
                // once on the next launch instead.
                var accepted = created
                if (try? await profiles.acceptTerms(version: Legal.termsVersion)) != nil {
                    accepted.termsVersion = Legal.termsVersion
                }
                guard let photo, let photos else { return accepted }
                // The profile exists now; a failed upload doesn't block sign-up; the photo can be added
                // later from the profile page.
                do {
                    let path = try await photos.upload(photo, to: .avatars, folder: userId)
                    return try await profiles.setAvatar(userId: userId, path: path)
                } catch {
                    return accepted
                }
            case .edit(let profile):
                return try await profiles.updateProfile(id: profile.id, update)
            }
        } catch .usernameTaken {
            // Someone took it between the check and the insert.
            usernameState = .taken
            return nil
        } catch {
            saveError = error.errorDescription
            return nil
        }
    }
}

/// Username (checked live), display name and avatar color. Also the Edit profile screen (`ProfileSetupModel(editing:)`).
struct ProfileSetupView: View {
    /// Called with the created or updated profile.
    let onCreated: (Profile) -> Void

    @State private var model: ProfileSetupModel
    @State private var isPhotoPickerPresented = false
    @State private var pickedPhoto: PhotosPickerItem?
    @FocusState private var focusedField: Field?

    private enum Field { case username, displayName }

    init(model: ProfileSetupModel, onCreated: @escaping (Profile) -> Void) {
        _model = State(initialValue: model)
        self.onCreated = onCreated
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(model.isEditing ? "Edit profile" : "Set up your profile")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text(model.isEditing ? "Changes show up for your crew right away." : "This is how your crew will see you.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                if model.isEditing {
                    Avatar(name: model.previewName.isEmpty ? "?" : model.previewName, color: model.avatarColor, size: .l)
                        .frame(maxWidth: .infinity)
                        .animation(Motion.quick, value: model.avatarColor)
                        .contentTransition(.opacity)
                } else {
                    photoStep
                }

                VStack(spacing: Spacing.s) {
                    FormField("Username", status: usernameStatus) {
                        HStack(spacing: Spacing.xxs) {
                            Text("@").foregroundStyle(.foamMuted)
                            TextField("username", text: Binding(get: { model.username }, set: { model.updateUsername($0) }))
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.next)
                                .focused($focusedField, equals: .username)
                                .onSubmit { focusedField = .displayName }
                        }
                    }

                    FormField("Display name", status: displayNameStatus) {
                        TextField("Your name", text: $model.displayName)
                            .textContentType(.name)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .focused($focusedField, equals: .displayName)
                    }
                }

                if model.isEditing {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("Avatar color")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .textCase(.uppercase)
                        ColorPickerRow(selection: $model.avatarColor)
                    }
                }

                if let saveError = model.saveError {
                    ErrorBanner(message: saveError) { save() }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.m)
            .padding(.bottom, Spacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.xs) {
                PrimaryButton(model.isEditing ? "Save" : "Continue", isLoading: model.isSaving, action: save)
                    .disabled(!model.canSave && !model.isSaving)
                if !model.isEditing {
                    TermsNotice()
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!model.isEditing)
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            Task { await model.usePhoto(from: item) }
        }
        .photoCropper(Binding(get: { model.cropRequest }, set: { model.cropRequest = $0 })) { cropped in
            model.useCroppedPhoto(cropped)
        }
        .animation(Motion.quick, value: model.photoChoice)
        .animation(Motion.quick, value: model.usernameState)
        // Once per error, not again while typing through invalid characters.
        .sensoryFeedback(trigger: model.usernameState) { old, new in
            new.isError && !old.isError ? Haptics.error : nil
        }
    }

    /// New profiles: add a photo, or use the default (initials on a colour).
    private var photoStep: some View {
        VStack(spacing: Spacing.s) {
            Button { isPhotoPickerPresented = true } label: {
                ZStack {
                    if let photo = model.photo {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: Avatar.Size.xl.rawValue, height: Avatar.Size.xl.rawValue)
                            .clipShape(Circle())
                            .transition(.opacity)
                    } else {
                        Avatar(name: model.previewName.isEmpty ? "?" : model.previewName, color: model.avatarColor, size: .xl)
                            .opacity(model.photoChoice == .initials ? 1 : 0.55)
                    }
                    if model.isLoadingPhoto {
                        ProgressView().tint(.foam)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.stout)
                        .frame(width: 32, height: 32)
                        .background(Color.foam, in: Circle())
                        .overlay { Circle().strokeBorder(Color.stout, lineWidth: 2) }
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.photo == nil ? "Add a profile photo" : "Change your profile photo")

            Text("Add a photo so your crew knows it's you.")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
                .multilineTextAlignment(.center)

            SecondaryButton(model.photo == nil ? "Add a photo" : "Choose another photo", systemImage: "photo") {
                isPhotoPickerPresented = true
            }

            Button(action: model.useInitials) {
                Label(
                    model.photoChoice == .initials ? "Using the default" : "No photo, use the default",
                    systemImage: model.photoChoice == .initials ? "checkmark.circle.fill" : "person.crop.circle"
                )
                .textStyle(.callout)
                .foregroundStyle(model.photoChoice == .initials ? Color.foam : Color.foamMuted)
                .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(model.photoChoice == .initials ? .isSelected : [])

            if let photoError = model.photoError {
                ErrorBanner(message: photoError) { isPhotoPickerPresented = true }
            }
        }
        .sensoryFeedback(Haptics.selection, trigger: model.photoChoice)
    }

    private var usernameStatus: FieldStatus {
        switch model.usernameState {
        case .empty: .help("3–20 characters: a–z, 0–9 and _.")
        case .tooShort: .help("At least 3 characters.")
        case .invalid(let message): .error(message)
        case .checking: .checking("Checking…")
        case .available where model.isEditing && model.username == originalUsername: .help("3–20 characters: a–z, 0–9 and _.")
        case .available: .success("@\(model.username) is available")
        case .taken: .error("That username is taken.")
        case .checkFailed(let message): .error(message)
        }
    }

    private var originalUsername: String? {
        if case .edit(let profile) = model.mode { profile.username } else { nil }
    }

    private var displayNameStatus: FieldStatus {
        let count = Validation.normalizedDisplayName(model.displayName).count
        if count > Validation.displayNameLength.upperBound {
            return .error("40 characters at most.")
        }
        return .none
    }

    private func save() {
        Task {
            if let profile = await model.save() {
                onCreated(profile)
            }
        }
    }
}

/// The 8 avatar presets as tappable swatches.
private struct ColorPickerRow: View {
    @Binding var selection: AvatarColor

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AvatarColor.allCases, id: \.self) { color in
                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 32, height: 32)
                        .padding(4)
                        .overlay {
                            Circle()
                                .strokeBorder(.foam, lineWidth: selection == color ? 2 : 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.accessibilityName)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
        .animation(Motion.quick, value: selection)
        .sensoryFeedback(Haptics.selection, trigger: selection)
    }
}

/// Signed in without a profile: the age gate first if it wasn't passed on this device, then profile setup.
struct ProfileSetupFlowView: View {
    let authSession: AuthSession

    @Environment(AppEnvironment.self) private var environment
    @Environment(SessionModel.self) private var session
    @State private var ageConfirmedAt: Date?
    @State private var isBlocked = false
    @State private var didLoad = false

    var body: some View {
        Group {
            if !didLoad {
                Color.stout.ignoresSafeArea()
            } else if isBlocked {
                AgeBlockedView { Task { await session.signOut() } }
            } else if let ageConfirmedAt {
                NavigationStack {
                    ProfileSetupView(
                        model: ProfileSetupModel(
                            userId: authSession.userId, ageConfirmedAt: ageConfirmedAt,
                            profiles: environment.profiles, photos: environment.photos,
                            displayName: environment.store.appleDisplayName ?? ""
                        ),
                        onCreated: session.profileCreated
                    )
                }
                .tint(.foam)
                .transition(.opacity)
            } else {
                NavigationStack {
                    AgeGateView(
                        onAdult: {
                            let now = Date.now
                            environment.store.ageConfirmedAt = now
                            withAnimation(Motion.standard) { ageConfirmedAt = now }
                        },
                        onUnderage: {
                            environment.store.isAgeBlocked = true
                            withAnimation(Motion.standard) { isBlocked = true }
                        }
                    )
                }
                .tint(.foam)
            }
        }
        .onAppear {
            guard !didLoad else { return }
            ageConfirmedAt = environment.store.ageConfirmedAt
            isBlocked = environment.store.isAgeBlocked
            didLoad = true
        }
    }
}

#Preview("Edit") {
    NavigationStack {
        ProfileSetupView(model: ProfileSetupModel(editing: .sample, profiles: MockProfileService()), onCreated: { _ in })
    }
    .preferredColorScheme(.dark)
}

#Preview {
    NavigationStack {
        ProfileSetupView(
            model: ProfileSetupModel(userId: Profile.sample.id, ageConfirmedAt: .now, profiles: MockProfileService(), photos: MockPhotoService()),
            onCreated: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
