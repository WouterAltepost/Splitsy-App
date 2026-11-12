import SwiftUI

@Observable @MainActor
final class DeleteAccountModel {
    /// What the user types to confirm. Exact match, uppercase.
    static let confirmationWord = "DELETE"

    var confirmation = "" {
        didSet { if confirmation != oldValue { errorMessage = nil } }
    }
    private(set) var isDeleting = false
    private(set) var errorMessage: String?

    private let auth: any AuthService
    private let store: LocalStore?

    init(auth: any AuthService, store: LocalStore? = nil) {
        self.auth = auth
        self.store = store
    }

    var canDelete: Bool {
        confirmation.trimmingCharacters(in: .whitespaces) == Self.confirmationWord && !isDeleting
    }

    /// On success the session ends and the app returns to onboarding by itself (`SessionModel`).
    func delete() async {
        guard canDelete else { return }
        isDeleting = true
        errorMessage = nil
        // The account is gone after this, so the phone opens on the first-time onboarding, not "Welcome back".
        // Cleared before the call because the sign out it causes moves the app on right away.
        let lastEmail = store?.lastSignInEmail
        store?.lastSignInEmail = nil
        do {
            try await auth.deleteAccount()
        } catch {
            store?.lastSignInEmail = lastEmail
            errorMessage = error.errorDescription
            isDeleting = false
        }
    }
}

/// Settings > Delete account: what goes, then a typed "DELETE" to confirm (SPEC 4.7, App Store requirement).
struct DeleteAccountView: View {
    @State private var model: DeleteAccountModel
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 48
    @ScaledMetric(relativeTo: .subheadline) private var iconColumn: CGFloat = 24

    init(model: DeleteAccountModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Image(systemName: "trash")
                    .font(.system(size: iconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.ruby)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Delete your account?")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("This can't be undone. Here's what happens:")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                Card {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        consequence("Your profile, scans and photos are deleted.", systemImage: "camera.viewfinder")
                        consequence("You leave all your crews. A crew you own passes to its longest-standing member.", systemImage: "person.3")
                        consequence("Plans you made that haven't started yet are removed.", systemImage: "calendar")
                        consequence("Your pour ratings are removed from the bars.", systemImage: "star")
                        consequence("Bars you added stay on the map for everyone.", systemImage: "mappin.and.ellipse")
                    }
                }

                FormField("Type \(DeleteAccountModel.confirmationWord) to confirm", status: status) {
                    TextField(DeleteAccountModel.confirmationWord, text: $model.confirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($isFieldFocused)
                        .disabled(model.isDeleting)
                        .onSubmit { delete() }
                        .accessibilityLabel("Type \(DeleteAccountModel.confirmationWord) to confirm")
                }

                if let message = model.errorMessage {
                    ErrorBanner(message: message) { delete() }
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            DestructiveButton("Delete account", style: .filled, isLoading: model.isDeleting, action: delete)
                .disabled(!model.canDelete && !model.isDeleting)
                .opacity(model.canDelete || model.isDeleting ? 1 : 0.4)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .background(Color.stout)
        }
        .screenBackground()
        .navigationTitle("Delete account")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.isDeleting)
        .interactiveDismissDisabled(model.isDeleting)
        .animation(Motion.quick, value: model.canDelete)
        .animation(Motion.standard, value: model.errorMessage)
        // The error haptic comes from ErrorBanner.
        .sensoryFeedback(Haptics.rejection, trigger: model.isDeleting) { _, deleting in deleting }
    }

    private var status: FieldStatus {
        model.canDelete ? .help("Ready. This deletes everything listed above.") : .help("Capital letters, exactly as shown.")
    }

    private func consequence(_ text: String, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: systemImage)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.foamMuted)
                .frame(width: iconColumn)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(.foam)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textStyle(.callout)
    }

    private func delete() {
        isFieldFocused = false
        Task { await model.delete() }
    }
}

#Preview {
    NavigationStack {
        DeleteAccountView(model: DeleteAccountModel(auth: MockAuthService()))
    }
    .preferredColorScheme(.dark)
}
