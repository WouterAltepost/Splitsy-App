import SwiftUI

/// Signed-out flow. First time on this phone: welcome → age gate → email → code (sign up). An account
/// has signed in here before: "Welcome back" log in → code, with a way to create a new account instead.
/// A verified code signs the user in, and `SessionModel` moves the app on from there.
@Observable @MainActor
final class OnboardingModel {
    enum Root { case welcome, logIn }

    enum Step: Hashable {
        case ageGate
        case email
        case logIn
        case code(email: String)
    }

    private(set) var root: Root
    var path: [Step] = []
    private(set) var isBlocked: Bool
    /// Prefills log in.
    let lastEmail: String?
    private let store: LocalStore

    init(store: LocalStore) {
        self.store = store
        self.isBlocked = store.isAgeBlocked
        self.lastEmail = store.lastSignInEmail
        self.root = store.lastSignInEmail == nil ? .welcome : .logIn
    }

    func start() {
        path = [.ageGate]
    }

    /// "I already have an account" on the welcome screen.
    func logIn() {
        path = [.logIn]
    }

    /// "Create an account" on log in: the first-time onboarding from the start.
    func createAccount() {
        withAnimation(Motion.standard) {
            root = .welcome
            path = []
        }
    }

    func ageConfirmed() {
        store.ageConfirmedAt = .now
        path.append(.email)
    }

    func ageBlocked() {
        store.isAgeBlocked = true
        isBlocked = true
    }

    func codeSent(to email: String) {
        path.append(.code(email: email))
    }

    func changeEmail() {
        if case .code = path.last { path.removeLast() }
    }
}

struct OnboardingFlowView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: OnboardingModel?

    var body: some View {
        // A ZStack with a background, not an empty Group: onAppear never fires on an empty Group.
        ZStack {
            Color.stout.ignoresSafeArea()
            if let model {
                flow(model)
            }
        }
        .onAppear {
            if model == nil { model = OnboardingModel(store: environment.store) }
        }
    }

    @ViewBuilder
    private func flow(_ model: OnboardingModel) -> some View {
        if model.isBlocked {
            AgeBlockedView()
                .transition(.opacity)
        } else {
            NavigationStack(path: Bindable(model).path) {
                Group {
                    switch model.root {
                    case .welcome:
                        WelcomeView(onStart: model.start, onLogIn: model.logIn)
                    case .logIn:
                        logInView(model)
                    }
                }
                .navigationDestination(for: OnboardingModel.Step.self) { step in
                    destination(for: step, model: model)
                }
            }
            .tint(.foam)
            .id(model.root)
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func destination(for step: OnboardingModel.Step, model: OnboardingModel) -> some View {
        switch step {
        case .ageGate:
            AgeGateView(onAdult: model.ageConfirmed, onUnderage: model.ageBlocked)
        case .email:
            EmailView(model: EmailModel(auth: environment.auth), onCodeSent: model.codeSent)
        case .logIn:
            logInView(model)
        case .code(let email):
            CodeEntryView(model: CodeEntryModel(email: email, auth: environment.auth), onChangeEmail: model.changeEmail)
        }
    }
}

extension OnboardingFlowView {
    fileprivate func logInView(_ model: OnboardingModel) -> some View {
        EmailView(
            model: EmailModel(auth: environment.auth, email: model.lastEmail ?? "", createsAccount: false),
            purpose: .logIn,
            onCreateAccount: model.createAccount,
            onCodeSent: model.codeSent
        )
    }
}

#Preview {
    OnboardingFlowView()
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
