import SwiftUI

/// Picks the part of the app to show from the session phase. Each switch is a plain cross-fade.
/// The loading screen stays on top until the session is known, and at least until the pint is poured
/// (`LaunchView.pourDuration`), so it never just flashes.
struct RootView: View {
    @Environment(SessionModel.self) private var session
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var minimumSplashElapsed = false

    private var showsSplash: Bool {
        !minimumSplashElapsed || session.phase == .launching
    }

    var body: some View {
        ZStack {
            switch session.phase {
            case .launching:
                Color.stout.ignoresSafeArea()
            case .launchFailed(let message):
                LaunchView(errorMessage: message, retry: session.retry)
            case .signedOut:
                OnboardingFlowView()
            case .needsProfile(let authSession):
                ProfileSetupFlowView(authSession: authSession)
            case .settingUp(let profile):
                SetupStepsFlowView(profile: profile)
            case .ready(let profile):
                if profile.isSuspended() {
                    SuspendedView(until: profile.bannedUntil)
                } else if profile.needsTerms {
                    TermsGateView(profile: profile)
                } else {
                    MainTabView(profile: profile)
                }
            }

            if showsSplash {
                LaunchView()
                    .transition(.opacity)
                    .zIndex(1)
            }

            if session.isSigningOut {
                SignOutCurtain()
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    .zIndex(2)
            }

            // Forced update: above everything, nothing to dismiss (21 Nov 2026).
            if environment.updateGate.isUpdateRequired && !showsSplash {
                UpdateRequiredView(current: environment.updateGate.current, minimum: environment.updateGate.minimum)
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .animation(Motion.standard, value: phaseKey)
        // The next account on this phone starts without these favourites.
        .onChange(of: phaseKey) { _, key in
            if key == 2 {
                environment.favorites.reset()
                environment.contentFilter.reset()
            }
        }
        .animation(Motion.standard, value: showsSplash)
        .animation(.easeOut(duration: 0.5), value: session.isSigningOut)
        .animation(Motion.standard, value: environment.updateGate.isUpdateRequired)
        .task { await environment.updateGate.check(force: true) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await environment.updateGate.check() }
            }
        }
        .task {
            try? await Task.sleep(for: reduceMotion ? .seconds(1.2) : LaunchView.pourDuration)
            minimumSplashElapsed = true
        }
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
        case .ready(let profile): profile.isSuspended() ? 7 : profile.needsTerms ? 6 : 5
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
