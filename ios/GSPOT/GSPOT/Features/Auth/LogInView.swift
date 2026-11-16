import SwiftUI

/// "Welcome back": the log in screen for someone who has used Splitsy on this phone (and where you land after
/// signing out). A pint pours in over a warm glow; the last email waits in a card, one tap from a code.
/// "Change" swaps the card for an email field. Shares `EmailModel` with sign up.
struct LogInView: View {
    let onCreateAccount: () -> Void
    let onCodeSent: (String) -> Void

    @State private var model: EmailModel
    @State private var isEditingEmail: Bool
    @State private var showsContent = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var pintWidth: CGFloat = 104
    #if DEBUG
    @State private var isPasswordSheetPresented = false
    #endif

    init(model: EmailModel, onCreateAccount: @escaping () -> Void, onCodeSent: @escaping (String) -> Void) {
        _model = State(initialValue: model)
        _isEditingEmail = State(initialValue: model.email.isEmpty)
        self.onCreateAccount = onCreateAccount
        self.onCodeSent = onCodeSent
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                hero
                    .padding(.top, Spacing.xl)

                VStack(spacing: Spacing.xs) {
                    Text("Welcome back")
                        .textStyle(.display)
                        .foregroundStyle(.foam)
                    Text("Your crew's been keeping score. Log in to see where you stand.")
                        .textStyle(.body)
                        .foregroundStyle(.foamMuted)
                        .multilineTextAlignment(.center)
                }
                .opacity(showsContent ? 1 : 0)
                .offset(y: showsContent || reduceMotion ? 0 : 12)

                Group {
                    if isEditingEmail {
                        emailField
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    } else {
                        accountCard
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                .opacity(showsContent ? 1 : 0)
                .offset(y: showsContent || reduceMotion ? 0 : 16)
            }
            .padding(.horizontal, Spacing.screen)
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: isEditingEmail)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { actions }
        .background { backdrop }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(Motion.respecting(reduceMotion, Motion.standard).delay(reduceMotion ? 0 : 0.35)) { showsContent = true }
            isFocused = isEditingEmail
        }
        .sensoryFeedback(Haptics.error, trigger: model.errorMessage) { _, new in new != nil }
        #if DEBUG
        .sheet(isPresented: $isPasswordSheetPresented) {
            DebugPasswordSignInView(email: model.email)
        }
        #endif
    }

    // MARK: Pieces

    /// The pint on a soft gold glow, like a pint under a bar light.
    private var hero: some View {
        PouringPint()
            .frame(width: pintWidth)
            .background {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color.gold.opacity(0.28), Color.gold.opacity(0)],
                        center: .center, startRadius: 0, endRadius: pintWidth * 1.3
                    ))
                    .frame(width: pintWidth * 2.6, height: pintWidth * 2.6)
                    .blur(radius: 8)
            }
    }

    private var backdrop: some View {
        ZStack {
            Color.stout
            LinearGradient(
                colors: [Color.surface.opacity(0.9), Color.stout],
                startPoint: .top, endPoint: .center
            )
        }
        .ignoresSafeArea()
    }

    /// The remembered account: initial, email, and a way to use another one.
    private var accountCard: some View {
        HStack(spacing: Spacing.s) {
            Text(String(model.email.prefix(1)).uppercased())
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(.stout)
                .frame(width: 44, height: 44)
                .background(Color.foam, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Log in as")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .textCase(.uppercase)
                Text(model.email)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.middle)
            }
            Spacer(minLength: Spacing.xs)
            Button("Change") {
                isEditingEmail = true
                isFocused = true
            }
            .textStyle(.callout)
            .foregroundStyle(.foam)
            .padding(.horizontal, Spacing.s)
            .frame(minHeight: 36)
            .glassEffect(.regular.interactive(), in: Capsule())
            .frame(minHeight: Spacing.minTouchTarget)
            .accessibilityLabel("Use another email")
        }
        .padding(Spacing.m)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.hairline, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var emailField: some View {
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
    }

    private var actions: some View {
        VStack(spacing: Spacing.xs) {
            PrimaryButton("Send my code", systemImage: "envelope.fill", isLoading: model.isSending, action: submit)
                .disabled(!model.canSubmit && !model.isSending)
            Text("We'll email you a 6-digit code. No password needed.")
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .multilineTextAlignment(.center)
            OrDivider(text: "or")
            AppleSignInButton()
            Button(action: onCreateAccount) {
                Text("New to Splitsy? \(Text("Create an account").foregroundStyle(Color.foam).bold())")
                    .foregroundStyle(Color.foamMuted)
                    .textStyle(.callout)
                    .frame(maxWidth: .infinity, minHeight: Spacing.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if DEBUG
            Button("Sign in with password (DEBUG)") { isPasswordSheetPresented = true }
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
            #endif
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.s)
        .opacity(showsContent ? 1 : 0)
    }

    private func submit() {
        Task {
            if let email = await model.submit() {
                onCodeSent(email)
            } else if !isEditingEmail {
                // A bad remembered email: let them fix it.
                isEditingEmail = true
            }
        }
    }
}

#Preview("Remembered") {
    NavigationStack {
        LogInView(
            model: EmailModel(auth: MockAuthService(), email: "wouter@example.com", createsAccount: false),
            onCreateAccount: {}, onCodeSent: { _ in }
        )
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}

#Preview("Empty") {
    NavigationStack {
        LogInView(model: EmailModel(auth: MockAuthService(), createsAccount: false), onCreateAccount: {}, onCodeSent: { _ in })
    }
    .previewEnvironment()
    .preferredColorScheme(.dark)
}
