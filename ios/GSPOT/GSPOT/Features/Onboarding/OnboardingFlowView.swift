import SwiftUI

/// Signed-out flow: welcome → age gate → email → code. A verified code signs the user in,
/// and `SessionModel` moves the app on from there.
@Observable @MainActor
final class OnboardingModel {
    enum Step: Hashable {
        case ageGate
        case email
        case code(email: String)
    }

    var path: [Step] = []
    private(set) var isBlocked: Bool
    private let store: LocalStore

    init(store: LocalStore) {
        self.store = store
        self.isBlocked = store.isAgeBlocked
    }

    func start() {
        path = [.ageGate]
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
                WelcomeView(onStart: model.start)
                    .navigationDestination(for: OnboardingModel.Step.self) { step in
                        destination(for: step, model: model)
                    }
            }
            .tint(.foam)
        }
    }

    @ViewBuilder
    private func destination(for step: OnboardingModel.Step, model: OnboardingModel) -> some View {
        switch step {
        case .ageGate:
            AgeGateView(onAdult: model.ageConfirmed, onUnderage: model.ageBlocked)
        case .email:
            EmailView(model: EmailModel(auth: environment.auth), onCodeSent: model.codeSent)
        case .code(let email):
            CodeEntryView(model: CodeEntryModel(email: email, auth: environment.auth), onChangeEmail: model.changeEmail)
        }
    }
}

#Preview {
    OnboardingFlowView()
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
