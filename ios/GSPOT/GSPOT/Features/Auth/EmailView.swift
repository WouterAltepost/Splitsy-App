import SwiftUI

@Observable @MainActor
final class EmailModel {
    var email = "" {
        didSet { if email != oldValue { errorMessage = nil } }
    }
    private(set) var isSending = false
    private(set) var errorMessage: String?

    private let auth: any AuthService
    /// Sign up creates the account for a new email; log in doesn't.
    private let createsAccount: Bool

    init(auth: any AuthService, email: String = "", createsAccount: Bool = true) {
        self.auth = auth
        self.email = email
        self.createsAccount = createsAccount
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
            try await auth.sendCode(to: normalized, createAccount: createsAccount)
            return normalized
        } catch {
            errorMessage = error.errorDescription
            return nil
        }
    }
}

/// Sign up: enter an email; a 6-digit code is sent to it. Logging in has its own screen (`LogInView`).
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
                    Text("Continue with Apple, or get a 6-digit code by email. No password needed.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                }

                AppleSignInButton()

                OrDivider(text: "or use your email")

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
            VStack(spacing: Spacing.xs) {
                PrimaryButton("Send code", isLoading: model.isSending, action: submit)
                    .disabled(!model.canSubmit && !model.isSending)
                TermsNotice()
            }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .padding(.top, Spacing.s)
                // Opaque, so text scrolled under the button doesn't show through.
                .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isFocused = model.email.isEmpty }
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

/// A hairline with a word in the middle, between two ways to sign in.
struct OrDivider: View {
    let text: String

    var body: some View {
        HStack(spacing: Spacing.s) {
            Rectangle().fill(.hairline).frame(height: 1)
            Text(text)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .fixedSize()
            Rectangle().fill(.hairline).frame(height: 1)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack {
        EmailView(model: EmailModel(auth: MockAuthService())) { _ in }
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}
