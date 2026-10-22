import SwiftUI

/// Picks the part of the app to show from the session phase. Each switch is a plain cross-fade.
struct RootView: View {
    @Environment(SessionModel.self) private var session

    var body: some View {
        ZStack {
            switch session.phase {
            case .launching:
                LaunchView()
            case .launchFailed(let message):
                LaunchView(errorMessage: message, retry: session.retry)
            case .signedOut:
                OnboardingFlowView()
            case .needsProfile(let authSession):
                ProfileSetupFlowView(authSession: authSession)
            case .settingUp(let profile):
                SetupStepsFlowView(profile: profile)
            case .ready(let profile):
                MainTabView(profile: profile)
            }
        }
        .animation(Motion.standard, value: phaseKey)
        .preferredColorScheme(.dark)
    }

    /// Animates only when the kind of screen changes, not when a profile inside it refreshes.
    private var phaseKey: Int {
        switch session.phase {
        case .launching: 0
        case .launchFailed: 1
        case .signedOut: 2
        case .needsProfile: 3
        case .settingUp: 4
        case .ready: 5
        }
    }
}

#Preview("Signed out") {
    let environment = AppEnvironment.mock()
    RootView()
        .previewEnvironment(environment)
        .environment(SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store))
}

#Preview("Signed in") {
    let environment = AppEnvironment.mockSignedIn()
    let session = SessionModel(auth: environment.auth, profiles: environment.profiles, store: environment.store)
    RootView()
        .previewEnvironment(environment)
        .environment(session)
        .task { await session.run() }
}
