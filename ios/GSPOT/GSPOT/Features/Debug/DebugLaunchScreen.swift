#if DEBUG
import CoreLocation
import MapKit
import SwiftUI

/// Opens one screen directly at launch, so screens can be checked in the Simulator without Xcode previews.
///
///     xcrun simctl launch booted com.altepost.GSPOT.dev -GSPOTScreen gallery
///
/// Values: `gallery`, `debug`, `scan`, `scanTab` (the scanner inside the tab bar), `scanViewfinder` (the camera frame, with a sample photo as the feed), `scanViewfinderTilted`, `scanViewfinderLevel` (the same with a fixed level reading), `scanGuideTip` (the one-time scan tip), `scanCountsFor` (a result with "Counts for"), `launch`, `launchFailed`, `welcome`, `age`, `blocked`, `email`, `code`,
/// `signOutCurtain` (the sign-out animation over the profile), `profileSetup`, `location`, `invite`, `profile`, `inviteSheet`, `map`, `mapDenied`, `barSheet`, `barSheetEmpty`, `addBar`,
/// `scanResult`, `scanPerfect`, `scanAnalysing`, `scanCooldown`, `barSheetRated`, `ratePicker`, `bestPours`, `scanRejected`, `scanFailed`, `scanDetail`, `profileHistory`, `barPicker`, `cameraPrimer`,
/// `groups`, `groupsEmpty`, `groupDetail`, `groupDetailQuiet`, `crewInfo`, `crewPlans`, `createCrew`, `joinCode`, `crewSettings`, `leaderboard`, `memberScans`, `groupMember` (the crew page with a member's splits pushed on top, inside the tabs), `winner`,
/// `eventForm`, `eventDetail`, `eventCancelled`, `eventBarPicker`, `reminderPrimer`,
/// `profileInsights`, `settings`, `editProfile`, `about`, `deleteAccount`, `houseRules`, `mapClustered` (zoomed out, so pins cluster),
/// `mapImporting` (a new area: "Looking for stout bars here…", then bars arrive), `mapOutside` (outside Europe), `mapFilters` (the filter sheet), `mapFiltered` (two filters on).
/// Feedback round 5: `userProfile` (someone you follow), `userProfileLocked` (someone you don't), `userProfileRequested`,
/// `findPeople` (searching "ie"), `followRequests`, `followers`, `barReport` (the bar sheet's report question).
/// Feedback round 6: `barsSplitAt` (the panel behind the profile's "Bars split at" tile), `tipNotice` (how a bar tip
/// turned out, over the map), `suggestBar` (your pending suggestion's sheet).
/// 18 Nov 2026: `addBarResults` ("The" typed: suggestions, "Not in the list?", already on the map), `addBarNoMatch`.
/// 23 Nov 2026 (feedback round 7): `globalLeaderboard`, `allBadges` (the full list), `photoCrop` (the profile
/// photo cropper on the app icon).
/// 21 Nov 2026: `updateRequired` (the forced-update screen, 1.1.1 against a 1.2.0 minimum).
/// `inviteSheet` is the join confirmation a `splitsy://join/<code>` link opens.
/// Every screen except `debug` runs on mock services, so nothing touches the backend.
enum DebugLaunchScreen: String {
    case gallery, debug, scan, scanTab, scanViewfinder, scanViewfinderTilted, scanViewfinderLevel, scanGuideTip, scanCountsFor
    case launch, launchFailed
    case welcome, age, blocked, email, code, logIn, logInNoAccount, signOutCurtain
    case profileSetup, location, invite, profile, inviteSheet
    case map, mapDenied, barSheet, barSheetEmpty, addBar
    case barSheetRated, ratePicker, bestPours
    case scanResult, scanPerfect, scanAnalysing, scanCooldown, scanRejected, scanFailed, scanDetail, profileHistory, barPicker, cameraPrimer
    case groups, groupsEmpty, groupDetail, groupDetailQuiet, crewInfo, crewPlans, createCrew, joinCode, crewSettings, leaderboard, memberScans, groupMember, winner
    case eventForm, eventDetail, eventCancelled, eventBarPicker, reminderPrimer
    case profileInsights, settings, editProfile, about, deleteAccount, houseRules, mapClustered
    case mapImporting, mapOutside, mapFilters, mapFiltered, mapPins, mapBadges
    case userProfile, userProfileLocked, userProfileRequested, findPeople, followRequests, followers, barReport
    case barsSplitAt, tipNotice, suggestBar
    case scanPaused, termsGate, suspended, suspendedTimed, reportSplit, blockedPeople, adminReports
    case addBarResults, addBarNoMatch
    case updateRequired
    case globalLeaderboard, allBadges, photoCrop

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
    @Namespace private var scanZoom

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
            ScanFlowView(model: ScanModel(scans: mock.scans, bars: mock.bars, location: MockLocationService(permission: .allowed), store: DebugScanFlow.tipSeen(mock.store), userId: Profile.sample.id))
        case .scanGuideTip:
            // The one-time tip before the first scan (phase 11), over the sample viewfinder (no camera here).
            ZStack {
                Color.black.ignoresSafeArea()
                ScanViewfinder(level: nil) {
                    Image(uiImage: SamplePintImage.uiImage).resizable().scaledToFill()
                }
                ScanGuideTip {}
            }
            .preferredColorScheme(.dark)
        case .scanCountsFor:
            ScanFlowView(model: DebugScanFlow.model(outcome: .success(.scored(.sample(), nil, cooldownUntil: .now.addingTimeInterval(1_200))), environment: mock))
        case .scanViewfinder, .scanViewfinderTilted, .scanViewfinderLevel:
            ZStack {
                Color.black.ignoresSafeArea()
                ScanViewfinder(level: screen == .scanViewfinder ? nil : DeviceLevel(
                    fixed: screen == .scanViewfinderLevel ? .init(roll: 0.01, pitch: -0.02) : .init(roll: 0.05, pitch: 0.17)
                )) {
                    Image(uiImage: SamplePintImage.uiImage).resizable().scaledToFill()
                }
            }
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
        case .logIn:
            NavigationStack {
                LogInView(model: EmailModel(auth: mock.auth, email: "wouter@example.com", createsAccount: false),
                          onCreateAccount: {}, onCodeSent: { _ in })
            }
        case .logInNoAccount:
            // The mock answers "no account" for emails starting with "new": tap Send my code to see the error.
            NavigationStack {
                LogInView(model: EmailModel(auth: mock.auth, email: "new@example.com", createsAccount: false),
                          onCreateAccount: {}, onCodeSent: { _ in })
            }
        case .signOutCurtain:
            ZStack {
                MainTabView(profile: .sample, initialTab: .groups)
                SignOutCurtain()
            }
            .task { await session?.run() }
        case .code:
            NavigationStack { CodeEntryView(model: CodeEntryModel(email: "wouter@example.com", auth: mock.auth)) {} }
        case .profileSetup:
            NavigationStack {
                ProfileSetupView(
                    model: ProfileSetupModel(userId: UUID(), ageConfirmedAt: .now, profiles: mock.profiles, photos: mock.photos, avatarColor: .teal),
                    onCreated: { _ in }
                )
            }
        case .location:
            NavigationStack { LocationPrimerView(model: LocationPrimerModel(location: MockLocationService())) {} }
        case .invite:
            NavigationStack { InviteCodeView(model: JoinCrewModel(groups: mock.groups, prefilledCode: "H8KQ3Z"), onJoined: { _ in }, onSkip: {}, onDone: {}) }
        case .profile:
            MainTabView(profile: .sample, initialTab: .profile)
                .task { await session?.run() }
        case .profileInsights:
            DebugProfileInsights(environment: mock)
        case .userProfile, .userProfileLocked, .userProfileRequested:
            NavigationStack {
                UserProfileView(
                    person: PersonSummary.samples[screen == .userProfile ? 0 : screen == .userProfileRequested ? 1 : 2],
                    me: Profile.sample.id, scanZoom: scanZoom, environment: mock
                )
                .peopleDestinations(me: Profile.sample.id, scanZoom: scanZoom, environment: mock)
            }
        case .tipNotice:
            MainTabView(profile: .sample, initialTab: .map)
                .environment(AppEnvironment.mock(
                    auth: MockAuthService(session: AuthSession(userId: Profile.sample.id, email: "wouter@example.com")),
                    profiles: MockProfileService(profiles: [.sample]),
                    bars: {
                        let bars = MockBarService()
                        bars.tipNotices = Array(MapTipNotice.samples.reversed())
                        return bars
                    }()
                ))
        case .suggestBar:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarDetailSheet(model: {
                        var bar = Bar.samples[2]
                        bar.pendingReview = true
                        return BarDetailModel(bar: bar, barService: MockBarService())
                    }())
                }
        case .barsSplitAt:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarsSplitAtSheet(model: ProfileInsightsModel(profiles: mock.profiles, userId: Profile.sample.id))
                }
        case .findPeople:
            NavigationStack { FindPeopleView(social: mock.social, initialQuery: "ie") }
        case .followRequests:
            NavigationStack { FollowRequestsView(social: mock.social) }
        case .followers:
            NavigationStack {
                FollowListView(list: .followers, userId: Profile.sample.id, name: "Wouter", me: Profile.sample.id, social: mock.social)
            }
        case .barReport:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarDetailSheet(model: {
                        let model = BarDetailModel(bar: Bar.samples[2], barService: MockBarService())
                        Task {
                            try? await Task.sleep(for: .seconds(1))
                            model.isReportPresented = true
                        }
                        return model
                    }())
                }
        case .scanPaused:
            ScanFlowView(model: ScanModel(
                scans: MockScanService(allowance: ScanAllowance(
                    cooldownUntil: nil, attemptsLeft: 30,
                    scoringPausedUntil: Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 1))
                )),
                bars: mock.bars,
                location: MockLocationService(permission: .allowed),
                store: DebugScanFlow.tipSeen(mock.store),
                userId: Profile.sample.id
            ))
        case .reportSplit:
            ReportSheet(model: ReportModel(kind: .scan, targetId: UUID(), moderation: mock.moderation, filter: mock.contentFilter))
        case .blockedPeople:
            NavigationStack { BlockedPeopleView(model: BlockedPeopleModel(moderation: mock.moderation, social: mock.social)) }
        case .adminReports:
            NavigationStack { AdminReportsView(model: AdminReportsModel(moderation: mock.moderation)) }
        case .termsGate:
            TermsGateView(profile: .sample)
        case .globalLeaderboard:
            NavigationStack {
                GlobalLeaderboardView(me: Profile.sample.id, isHidden: false, service: mock.competitions)
            }
        case .allBadges:
            NavigationStack { DebugAllBadges(model: BadgesModel(profiles: mock.profiles, store: mock.store, userId: Profile.sample.id)) }
        case .photoCrop:
            PhotoCropView(image: UIImage(named: "AppMark") ?? UIImage(), onCancel: {}, onChoose: { _ in })
        case .updateRequired:
            UpdateRequiredView(current: AppVersion("1.1.1"), minimum: AppVersion("1.2.0"))
        case .suspended:
            SuspendedView()
        case .suspendedTimed:
            SuspendedView(until: .now.addingTimeInterval(7 * 86_400))
        case .settings:
            NavigationStack { SettingsView(profile: .sample) }
        case .editProfile:
            NavigationStack { ProfileSetupView(model: ProfileSetupModel(editing: .sample, profiles: mock.profiles)) { _ in } }
        case .about:
            NavigationStack { AboutView() }
        case .deleteAccount:
            NavigationStack { DeleteAccountView(model: DeleteAccountModel(auth: mock.auth)) }
        case .houseRules:
            NavigationStack { HouseRulesView {} }
        case .inviteSheet:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    JoinCrewSheet(model: JoinCrewModel(groups: mock.groups, prefilledCode: "H8KQ3Z")) { _ in }
                }
        case .map:
            MapScreen(model: MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed)))
        case .mapPins:
            DebugPinGallery()
        case .mapBadges:
            // A favourite (heart) and a rated bar (star) on the real map (phase 11).
            MapScreen(model: {
                let model = MapModel(
                    barService: MockBarService(myRatings: [Bar.samples[1].id: 8, Bar.samples[2].id: 9]),
                    location: MockLocationService(permission: .allowed, location: nil)
                )
                model.cameraPosition = .region(MKCoordinateRegion(
                    center: Bar.defaultCenter, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                ))
                return model
            }())
        case .mapClustered:
            MapScreen(model: {
                let model = MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed, location: nil))
                model.cameraPosition = .region(MKCoordinateRegion(
                    center: Bar.defaultCenter, span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
                ))
                return model
            }())
        case .mapFilters, .mapFiltered:
            // The filter sheet open, or the map with two filters on (Football + Top rated).
            MapScreen(model: {
                let model = MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed))
                model.toggle(.football)
                model.toggleTopRated()
                if screen == .mapFilters { model.sheet = .filters }
                return model
            }())
        case .mapImporting:
            // Pending for about 20 seconds (5 lookups, 4 s apart), then the sample bars arrive.
            MapScreen(model: MapModel(
                barService: MockBarService(bars: [], cellLookups: 5, importedBars: Bar.samples),
                location: MockLocationService(permission: .allowed)
            ))
        case .mapOutside:
            MapScreen(model: MapModel(
                barService: MockBarService(bars: [], outsideRegion: true),
                location: MockLocationService(permission: .allowed)
            ))
        case .mapDenied:
            MapScreen(model: MapModel(barService: MockBarService(), location: MockLocationService(permission: .denied)))
        case .barSheet, .barSheetEmpty:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    BarDetailSheet(model: BarDetailModel(
                        bar: Bar.samples[screen == .barSheet ? 0 : 2],
                        barService: MockBarService(),
                        planner: BarPlanner(groups: mock.groups, reminders: mock.reminders, me: Profile.sample.id)
                    ))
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
        case .addBarResults, .addBarNoMatch:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    AddBarSheet(
                        model: {
                            let model = AddBarModel(
                                barService: MockBarService(),
                                region: MKCoordinateRegion(center: Bar.defaultCenter, latitudinalMeters: 2000, longitudinalMeters: 2000),
                                origin: CLLocation(latitude: Bar.defaultCenter.latitude, longitude: Bar.defaultCenter.longitude),
                                knownBars: Bar.samples
                            )
                            model.query = screen == .addBarResults ? "The" : "Fahy's"
                            return model
                        }(),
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
                store: DebugScanFlow.tipSeen(mock.store),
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
        case .scanTab:
            MainTabView(profile: .sample, initialTab: .scan)
                .task { await session?.run() }
        case .groups:
            MainTabView(profile: .sample, initialTab: .groups)
                .task { await session?.run() }
        case .groupsEmpty:
            GroupsListView(profile: .sample, path: .constant([]))
                .environment(AppEnvironment.mock(groups: MockGroupService(crews: [])))
        case .groupDetail:
            NavigationStack {
                GroupDetailView(crewId: Crew.sample.id, initialCrew: nil, me: .sample, scanZoom: scanZoom, environment: mock)
            }
            // The `winner` screen shows the celebration; here it would cover the crew.
            .onAppear { mock.store.markCelebrationSeen(for: PastCompetition.samples[0].id) }
        case .groupDetailQuiet:
            let quiet = AppEnvironment.mock(competitions: MockCompetitionService(current: nil, past: []))
            NavigationStack {
                GroupDetailView(crewId: Crew.quietSample.id, initialCrew: nil, me: .sample, scanZoom: scanZoom, environment: quiet)
            }
        case .crewInfo:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    DebugCrewInfo(environment: mock)
                }
        case .crewPlans:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    DebugCrewPlans(environment: mock)
                }
        case .createCrew:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    CreateCrewSheet(model: CreateCrewModel(groups: mock.groups, photos: mock.photos)) { _ in }
                }
        case .joinCode:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    JoinCrewSheet(model: JoinCrewModel(groups: mock.groups)) { _ in }
                }
        case .crewSettings:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    CrewSettingsSheet(model: {
                        let model = CrewSettingsModel(crew: .sample, groups: mock.groups)
                        model.round.length = .custom
                        return model
                    }()) {}
                }
        case .leaderboard:
            NavigationStack {
                LeaderboardView(competition: .sample, me: Profile.sample.id, environment: mock)
            }
        case .memberScans:
            NavigationStack {
                MemberScansView(competition: .sample, standing: Standing.samples[1], me: Profile.sample.id, scanZoom: scanZoom, environment: mock)
            }
        case .groupMember:
            DebugGroupMember()
                .onAppear { mock.store.markCelebrationSeen(for: PastCompetition.samples[0].id) }
        case .winner:
            WinnerCelebrationView(past: PastCompetition.samples[0], me: Profile.sample.id) {}
        case .eventForm:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    EventFormSheet(model: EventFormModel(mode: .create(crewId: Crew.sample.id, bar: Bar.samples[0]), service: mock.events)) { _ in }
                }
        case .eventDetail, .eventCancelled:
            NavigationStack {
                EventDetailView(
                    eventId: screen == .eventDetail ? CrewEvent.sample.id : CrewEvent.cancelledSample.id,
                    crewId: Crew.sample.id, me: Profile.sample.id, environment: mock
                )
            }
        case .eventBarPicker:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    EventBarPickerSheet(
                        model: EventBarPickerModel(barService: mock.bars, location: MockLocationService(permission: .allowed)),
                        selected: Bar.samples[0]
                    ) { _ in }
                }
        case .reminderPrimer:
            Color.stout.ignoresSafeArea()
                .sheet(isPresented: .constant(true)) {
                    ReminderPrimerView(onAllow: {}, onNotNow: {})
                }
        }
    }
}
/// Drives a mock scanner straight to the screen for `outcome`, with the sample photo.
/// A nil outcome never finishes, so the analysing animation stays on screen.
@MainActor
enum DebugScanFlow {
    /// The store with the one-time scan tip marked as seen, so screenshots show the scanner itself.
    static func tipSeen(_ store: LocalStore) -> LocalStore {
        store.hasSeenScanGuideTip = true
        return store
    }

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
            store: tipSeen(environment.store),
            userId: Profile.sample.id,
            groups: environment.groups
        )
        Task {
            await model.start()
            model.usePickedPhoto(PickedPhoto.ScanPick(image: SamplePintImage.uiImage, takenAt: .now))
            await model.use()
        }
        return model
    }
}

/// The crew info sheet on a loaded mock crew.
private struct DebugCrewInfo: View {
    @State private var model: GroupDetailModel

    init(environment: AppEnvironment) {
        _model = State(initialValue: GroupDetailModel(
            crewId: Crew.sample.id, initialCrew: .sample, me: Profile.sample.id, groups: environment.groups,
            competitions: environment.competitions, scans: environment.scans, photos: environment.photos,
            store: environment.store
        ))
    }

    var body: some View {
        CrewInfoSheet(model: model) { _ in }
            .task { await model.refresh() }
    }
}

/// The crew page with one member's splits pushed on top, inside the tab bar, as a real tap would leave it.
private struct DebugGroupMember: View {
    @State private var path: [CrewRoute] = [.crew(Crew.sample.id), .memberScans(.sample, Standing.samples[0])]

    var body: some View {
        TabView {
            Tab("Groups", systemImage: "person.3") {
                GroupsListView(profile: .sample, path: $path)
            }
            Tab("Profile", systemImage: "person.crop.circle") { Color.stout }
        }
        .tint(.foam)
    }
}

/// The plans sheet on mock plans.
private struct DebugCrewPlans: View {
    @State private var events: CrewEventsModel

    init(environment: AppEnvironment) {
        _events = State(initialValue: CrewEventsModel(
            crewId: Crew.sample.id, me: Profile.sample.id, events: environment.events, reminders: environment.reminders
        ))
    }

    var body: some View {
        CrewPlansSheet(events: events, members: Crew.sample.sortedMembers, me: Profile.sample.id) { _ in }
            .task { await events.load() }
    }
}

/// The profile charts and "Your bars" on their own, below the fold of the profile.
private struct DebugProfileInsights: View {
    @State private var model: ProfileInsightsModel

    init(environment: AppEnvironment) {
        _model = State(initialValue: ProfileInsightsModel(profiles: environment.profiles, userId: Profile.sample.id))
    }

    var body: some View {
        ScrollView {
            ProfileInsightsSection(model: model)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.l)
        }
        .screenBackground()
        .task { await model.load() }
    }
}

/// Every pin variant side by side (phase 11: heart for favourites, star for bars you rated).
private struct DebugPinGallery: View {
    private let crown = CrownPin(barId: UUID(), holderId: UUID(), isMe: true, avatarColor: .taupe, score: 96)

    var body: some View {
        ZStack {
            Color.surface.ignoresSafeArea()
            Grid(horizontalSpacing: Spacing.xl, verticalSpacing: Spacing.xl) {
                GridRow {
                    item("Plain") { BarPin(name: "A", status: .confirmed, isSelected: false) }
                    item("Favourite") { BarPin(name: "B", status: .confirmed, isSelected: false, isFavorite: true) }
                    item("Rated") { BarPin(name: "C", status: .confirmed, isSelected: false, isRated: true) }
                }
                GridRow {
                    item("Both + 8.4") {
                        BarPin(name: "D", status: .confirmed, isSelected: false, rating: 8.4, isFavorite: true, isRated: true)
                    }
                    item("Crown + heart") {
                        BarPin(name: "E", status: .confirmed, isSelected: false, crown: crown, isFavorite: true)
                    }
                    item("Unconfirmed") { BarPin(name: "F", status: .unconfirmed, isSelected: false, isRated: true) }
                }
                GridRow {
                    item("Pending") { BarPin(name: "G", status: .unconfirmed, isSelected: false, isPending: true) }
                    item("Pending, rated") {
                        BarPin(name: "H", status: .unconfirmed, isSelected: false, isPending: true, isFavorite: true, isRated: true)
                    }
                    item("Selected") { BarPin(name: "I", status: .confirmed, isSelected: true, isFavorite: true, isRated: true) }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func item(_ title: String, @ViewBuilder pin: () -> some View) -> some View {
        VStack(spacing: Spacing.xs) {
            pin()
            Text(title).textStyle(.caption).foregroundStyle(.foamMuted)
        }
        .frame(width: 96)
    }
}
#endif

#if DEBUG
/// `AllBadgesView` loads nothing itself (the profile's card already did): load the mock badges first.
private struct DebugAllBadges: View {
    let model: BadgesModel

    var body: some View {
        AllBadgesView(model: model)
            .task { await model.load() }
    }
}
#endif
