#if DEBUG
import SwiftUI

@Observable @MainActor
final class DebugPasswordSignInModel {
    var email: String
    var password = ""
    private(set) var isSigningIn = false
    private(set) var errorMessage: String?

    private let auth: any AuthService

    init(email: String, auth: any AuthService) {
        self.email = email
        self.auth = auth
    }

    var canSubmit: Bool { !email.isEmpty && !password.isEmpty && !isSigningIn }

    /// True when signed in. The session change then moves the app on by itself.
    func signIn() async -> Bool {
        isSigningIn = true
        errorMessage = nil
        defer { isSigningIn = false }
        do {
            try await auth.signInWithPassword(email: Validation.normalizedEmail(email), password: password)
            return true
        } catch {
            errorMessage = error.errorDescription
            return false
        }
    }
}

/// DEBUG builds only: sign in with a test account created in the Supabase dashboard,
/// while the email template doesn't send the 6-digit code yet. Compiled out of Release.
struct DebugPasswordSignInView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let email: String

    @State private var model: DebugPasswordSignInModel?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.stout.ignoresSafeArea()
                if let model {
                    form(model)
                }
            }
            .screenBackground()
            .navigationTitle("Password sign-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.stout)
        .onAppear {
            if model == nil { model = DebugPasswordSignInModel(email: email, auth: environment.auth) }
        }
    }

    private func form(_ model: DebugPasswordSignInModel) -> some View {
        @Bindable var model = model
        return VStack(spacing: Spacing.m) {
            Label("DEBUG only. Use a test user from Supabase → Authentication → Users.", systemImage: "ladybug")
                .textStyle(.callout)
                .foregroundStyle(.foamMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            FormField("Email") {
                TextField("test@example.com", text: $model.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            FormField("Password", status: model.errorMessage.map(FieldStatus.error) ?? .none) {
                SecureField("Password", text: $model.password)
                    .textContentType(.password)
                    .onSubmit(signIn)
            }
            PrimaryButton("Sign in", isLoading: model.isSigningIn, action: signIn)
                .disabled(!model.canSubmit && !model.isSigningIn)
            Spacer()
        }
        .padding(Spacing.screen)
    }

    private func signIn() {
        guard let model else { return }
        Task {
            if await model.signIn() { dismiss() }
        }
    }
}

#Preview {
    DebugPasswordSignInView(email: "test@example.com")
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
#endif
