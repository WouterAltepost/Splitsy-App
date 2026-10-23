#if DEBUG
import CoreLocation
import MapKit
import SwiftUI

/// Opens one screen directly at launch, so screens can be checked in the Simulator without Xcode previews.
///
///     xcrun simctl launch booted com.altepost.GSPOT -GSPOTScreen gallery
///
/// Values: `gallery`, `debug`, `scan`, `launch`, `launchFailed`, `welcome`, `age`, `blocked`, `email`, `code`,
/// `profileSetup`, `location`, `invite`, `profile`, `inviteSheet`, `map`, `mapDenied`, `barSheet`, `barSheetEmpty`, `addBar`,
/// `scanResult`, `scanPerfect`, `scanAnalysing`, `scanCooldown`, `barSheetRated`, `ratePicker`, `bestPours`, `scanRejected`, `scanFailed`, `scanDetail`, `profileHistory`, `barPicker`, `cameraPrimer`.
/// Every screen except `debug` runs on mock services, so nothing touches the backend.
enum DebugLaunchScreen: String {
    case gallery, debug, scan
    case launch, launchFailed
    case welcome, age, blocked, email, code
    case profileSetup, location, invite, profile, inviteSheet
    case map, mapDenied, barSheet, barSheetEmpty, addBar
    case barSheetRated, ratePicker, bestPours
    case scanResult, scanPerfect, scanAnalysing, scanCooldown, scanRejected, scanFailed, scanDetail, profileHistory, barPicker, cameraPrimer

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
            ScanFlowView(model: ScanModel(scans: mock.scans, bars: mock.bars, location: MockLocationService(permission: .allowed), store: mock.store, userId: Profile.sample.id))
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
        case .scanResult:
            ScanResultView(scan: .sample(), display: nil, photo: SamplePintImage.uiImage, onDone: {})
                .screenBackground()
        case .scanPerfect:
            ScanResultView(scan: .perfectSample, display: nil, photo: SamplePintImage.uiImage, onDone: {})
                .screenBackground()
        case .scanAnalysing:
            ScanFlowView(model: DebugScanFlow.model(outcome: nil, environment: mock))
        case .barSheetRated:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarDetailSheet(model: BarDetailModel(bar: Bar.samples[0], barService: MockBarService(myRatings: [Bar.samples[0].id: 9])))
                }
        case .ratePicker:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    RatePourSheet(model: BarDetailModel(bar: Bar.samples[0], barService: MockBarService()))
                }
        case .bestPours:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BestPoursSheet(model: BestPoursModel(barService: MockBarService(), center: Bar.defaultCenter)) { _ in }
                }
        case .scanCooldown:
            ScanFlowView(model: ScanModel(
                scans: MockScanService(allowance: ScanAllowance(cooldownUntil: .now.addingTimeInterval(716), attemptsLeft: 27)),
                bars: mock.bars,
                location: MockLocationService(permission: .allowed),
                store: mock.store,
                userId: Profile.sample.id
            ))
        case .scanRejected:
            ScanFlowView(model: DebugScanFlow.model(outcome: .success(.rejected(.rejectedSample)), environment: mock))
        case .scanFailed:
            ScanFlowView(model: DebugScanFlow.model(outcome: .failure(.scoringUnavailable), environment: mock))
        case .scanDetail:
            NavigationStack { ScanDetailView(scan: .sample(), service: mock.scans) }
        case .profileHistory:
            MainTabView(profile: .sample, initialTab: .profile)
                .task { await session?.run() }
        case .barPicker:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarPickerSheet(
                        model: BarPickerModel(barService: mock.bars, location: CLLocation(latitude: 52.3699, longitude: 4.8971)),
                        current: .bar(Bar.samples[0]),
                        onChoose: { _ in }
                    )
                }
        case .cameraPrimer:
            CameraPrimerView {}
        }
    }
}
/// Drives a mock scanner straight to the screen for `outcome`, with the sample photo.
/// A nil outcome never finishes, so the analysing animation stays on screen.
@MainActor
enum DebugScanFlow {
    static func model(outcome: Result<ScoreOutcome, ScanServiceError>?, environment: AppEnvironment) -> ScanModel {
        let scans = MockScanService(
            outcomes: [outcome ?? .failure(.scoringUnavailable)],
            latency: .zero,
            scoreDuration: outcome == nil ? .seconds(3_600) : .seconds(2)
        )
        let model = ScanModel(
            scans: scans,
            bars: environment.bars,
            location: MockLocationService(permission: .allowed),
            store: environment.store,
            userId: Profile.sample.id
        )
        Task {
            await model.start()
            model.usePickedPhoto(SamplePintImage.uiImage)
            await model.use()
        }
        return model
    }
}
#endif
