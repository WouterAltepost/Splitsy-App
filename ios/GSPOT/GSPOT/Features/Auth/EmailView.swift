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

/// Enter an email; a 6-digit code is sent to it. Also the "Welcome back" log in screen (`purpose: .logIn`).
struct EmailView: View {
    enum Purpose { case signUp, logIn }

    var purpose: Purpose = .signUp
    /// Log in only: "New to Splitsy? Create an account".
    var onCreateAccount: (() -> Void)?
    let onCodeSent: (String) -> Void

    @State private var model: EmailModel
    @FocusState private var isFocused: Bool
    #if DEBUG
    @State private var isPasswordSheetPresented = false
    #endif

    init(model: EmailModel, purpose: Purpose = .signUp, onCreateAccount: (() -> Void)? = nil,
         onCodeSent: @escaping (String) -> Void) {
        _model = State(initialValue: model)
        self.purpose = purpose
        self.onCreateAccount = onCreateAccount
        self.onCodeSent = onCodeSent
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(purpose == .logIn ? "Welcome back" : "What's your email?")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text(purpose == .logIn
                         ? "Log in with your email. We'll send you a 6-digit code, no password needed."
                         : "We'll send you a 6-digit code to sign in. No password needed.")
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

                if let onCreateAccount {
                    Button(action: onCreateAccount) {
                        Text("New to Splitsy? \(Text("Create an account").foregroundStyle(Color.foam).bold())")
                            .foregroundStyle(Color.foamMuted)
                            .textStyle(.callout)
                            .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
            PrimaryButton(purpose == .logIn ? "Log in" : "Send code", isLoading: model.isSending, action: submit)
                .disabled(!model.canSubmit && !model.isSending)
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.m)
                .padding(.top, Spacing.s)
                // Opaque, so text scrolled under the button doesn't show through.
                .background(Color.stout)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        // Log in usually has the email filled in already; don't pop the keyboard over the screen then.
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

#Preview {
    NavigationStack {
        EmailView(model: EmailModel(auth: MockAuthService())) { _ in }
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}

#Preview("Log in") {
    NavigationStack {
        EmailView(
            model: EmailModel(auth: MockAuthService(), email: "wouter@example.com", createsAccount: false),
            purpose: .logIn, onCreateAccount: {}
        ) { _ in }
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}
