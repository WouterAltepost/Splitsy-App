import SwiftUI

@Observable @MainActor
final class EmailModel {
    var email = "" {
        didSet { if email != oldValue { errorMessage = nil } }
    }
    private(set) var isSending = false
    private(set) var errorMessage: String?

    private let auth: any AuthService

    init(auth: any AuthService) {
        self.auth = auth
    }

    var canSubmit: Bool { !email.trimmingCharacters(in: .whitespaces).isEmpty && !isSending }

    /// Sends the code. Returns the normalized email on success.
    func submit() async -> String? {
        let normalized = Validation.normalizedEmail(email)
        guard Validation.isValidEmail(normalized) else {
            errorMessage = AuthServiceError.invalidEmail.errorDescription
            return nil
        }
        isSending = true
        defer { isSending = false }
        do {
            try await auth.sendCode(to: normalized)
            return normalized
        } catch {
            errorMessage = error.errorDescription
            return nil
        }
    }
}

/// Enter an email; a 6-digit code is sent to it.
struct EmailView: View {
    let onCodeSent: (String) -> Void

    @State private var model: EmailModel
    @FocusState private var isFocused: Bool
    #if DEBUG
    @State private var isPasswordSheetPresented = false
    #endif

    init(model: EmailModel, onCodeSent: @escaping (String) -> Void) {
        _model = State(initialValue: model)
        self.onCodeSent = onCodeSent
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("What's your email?")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("We'll send you a 6-digit code to sign in. No password needed.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                FormField("Email", status: model.errorMessage.map(FieldStatus.error) ?? .none) {
                    TextField("you@example.com", text: $model.email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.send)
                        .focused($isFocused)
                        .onSubmit(submit)
                }

                #if DEBUG
                Button("Sign in with password (DEBUG)") { isPasswordSheetPresented = true }
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .frame(minHeight: Spacing.minTouchTarget)
                #endif
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Send code", isLoading: model.isSending, action: submit)
                .disabled(!model.canSubmit && !model.isSending)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .padding(.top, Spacing.s)
                // Opaque, so text scrolled under the button doesn't show through.
                .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isFocused = true }
        .sensoryFeedback(Haptics.error, trigger: model.errorMessage) { _, new in new != nil }
        #if DEBUG
        .sheet(isPresented: $isPasswordSheetPresented) {
            DebugPasswordSignInView(email: model.email)
        }
        #endif
    }

    private func submit() {
        Task {
            if let email = await model.submit() {
                onCodeSent(email)
            }
        }
    }
}

#Preview {
    NavigationStack {
        EmailView(model: EmailModel(auth: MockAuthService())) { _ in }
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}
