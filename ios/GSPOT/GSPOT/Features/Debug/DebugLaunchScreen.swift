#if DEBUG
import MapKit
import SwiftUI

/// Opens one screen directly at launch, so screens can be checked in the Simulator without Xcode previews.
///
///     xcrun simctl launch booted com.altepost.GSPOT -GSPOTScreen gallery
///
/// Values: `gallery`, `debug`, `scan`, `launch`, `launchFailed`, `welcome`, `age`, `blocked`, `email`, `code`,
/// `profileSetup`, `location`, `invite`, `profile`, `inviteSheet`, `map`, `mapDenied`, `barSheet`, `barSheetEmpty`, `addBar`.
/// Every screen except `debug` runs on mock services, so nothing touches the backend.
enum DebugLaunchScreen: String {
    case gallery, debug, scan
    case launch, launchFailed
    case welcome, age, blocked, email, code
    case profileSetup, location, invite, profile, inviteSheet
    case map, mapDenied, barSheet, barSheetEmpty, addBar

    static var requested: DebugLaunchScreen? {
        UserDefaults.standard.string(forKey: "GSPOTScreen").flatMap(DebugLaunchScreen.init(rawValue:))
    }

    func view() -> some View {
        DebugLaunchScreenHost(screen: self)
    }
}

private struct DebugLaunchScreenHost: View {
    let screen: DebugLaunchScreen

    @Environment(AppEnvironment.self) private var liveEnvironment
    @State private var mock = AppEnvironment.mockSignedIn()
    @State private var session: SessionModel?

    var body: some View {
        ZStack {
            Color.stout.ignoresSafeArea()
            if let session {
                content
                    .environment(mock)
                    .environment(session)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if session == nil {
                session = SessionModel(auth: mock.auth, profiles: mock.profiles, store: mock.store)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        case .gallery:
            NavigationStack { ComponentGalleryView() }
        case .debug:
            NavigationStack { DebugSettingsView(model: DebugSettingsModel(health: liveEnvironment.health)) }
        case .scan:
            ScanPlaceholderView()
        case .launch:
            LaunchView()
        case .launchFailed:
            LaunchView(errorMessage: AuthServiceError.network.errorDescription) {}
        case .welcome:
            OnboardingFlowView()
        case .age:
            NavigationStack { AgeGateView(onAdult: {}, onUnderage: {}) }
        case .blocked:
            AgeBlockedView()
        case .email:
            NavigationStack { EmailView(model: EmailModel(auth: mock.auth)) { _ in } }
        case .code:
            NavigationStack { CodeEntryView(model: CodeEntryModel(email: "wouter@example.com", auth: mock.auth)) {} }
        case .profileSetup:
            NavigationStack {
                ProfileSetupView(
                    model: ProfileSetupModel(userId: UUID(), ageConfirmedAt: .now, profiles: mock.profiles, avatarColor: .teal),
                    onCreated: { _ in }
                )
            }
        case .location:
            NavigationStack { LocationPrimerView(model: LocationPrimerModel(location: MockLocationService())) {} }
        case .invite:
            NavigationStack { InviteCodeView(model: InviteCodeModel(prefilledCode: "XK7P2Q"), onSave: { _ in }, onSkip: {}, onDone: {}) }
        case .profile:
            MainTabView(profile: .sample, initialTab: .profile)
                .task { await session?.run() }
        case .inviteSheet:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) { PendingInviteSheet(code: "XK7P2Q") }
        case .map:
            MapScreen(model: MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed)))
        case .mapDenied:
            MapScreen(model: MapModel(barService: MockBarService(), location: MockLocationService(permission: .denied)))
        case .barSheet, .barSheetEmpty:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarDetailSheet(model: BarDetailModel(bar: Bar.samples[screen == .barSheet ? 0 : 2], barService: MockBarService()))
                }
        case .addBar:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    AddBarSheet(
                        model: AddBarModel(
                            barService: MockBarService(),
                            region: MKCoordinateRegion(center: Bar.defaultCenter, latitudinalMeters: 2000, longitudinalMeters: 2000),
                            origin: nil,
                            knownBars: Bar.samples
                        ),
                        onFinish: { _ in }
                    )
                }
        }
    }
}
#endif
