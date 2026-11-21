import Observation
import Supabase
import SwiftUI

/// Holds every service. Injected once at the root with `.environment(_:)`;
/// screens read it with `@Environment(AppEnvironment.self)` and hand services to their models.
@Observable
final class AppEnvironment {
    let auth: any AuthService
    let profiles: any ProfileService
    let social: any SocialService
    let moderation: any ModerationService
    let bars: any BarService
    let scans: any ScanService
    let groups: any GroupService
    let competitions: any CompetitionService
    let events: any EventService
    let photos: any PhotoService
    let health: any HealthCheckService
    let appVersions: any AppVersionService
    let location: any LocationService
    let store: LocalStore
    let reminders: EventReminders
    /// Shared by the map and the bar sheet.
    let favorites: BarFavorites
    /// The back camera, kept for the app's life so the Scan tab opens instantly (see `CameraController`).
    let camera = CameraController()
    /// Forced updates: covers the app when this build is older than the founders' minimum (21 Nov 2026).
    let updateGate: UpdateGate
    /// What this user reported (hidden on this phone at once). Loaded when the app opens.
    let contentFilter = ContentFilter()
    /// Bumped when the map's bar set may be stale, e.g. after a map-tip outcome was shown (phase 11): a rejected
    /// suggestion must disappear from the map straight away, not after the next launch.
    var barsRefreshToken = 0

    init(
        auth: any AuthService,
        profiles: any ProfileService,
        social: any SocialService,
        moderation: any ModerationService,
        bars: any BarService,
        scans: any ScanService,
        groups: any GroupService,
        competitions: any CompetitionService,
        events: any EventService,
        photos: any PhotoService,
        health: any HealthCheckService,
        appVersions: any AppVersionService,
        location: any LocationService,
        store: LocalStore,
        reminders: EventReminders,
        currentVersion: AppVersion? = .current
    ) {
        self.auth = auth
        self.profiles = profiles
        self.social = social
        self.moderation = moderation
        self.bars = bars
        self.scans = scans
        self.groups = groups
        self.competitions = competitions
        self.events = events
        self.photos = photos
        self.health = health
        self.appVersions = appVersions
        self.location = location
        self.store = store
        self.reminders = reminders
        self.favorites = BarFavorites(bars: bars)
        self.updateGate = UpdateGate(service: appVersions, store: store, current: currentVersion)
    }

    static func live() -> AppEnvironment {
        let client = SupabaseClient.shared
        let events = LiveEventService(client: client)
        let store = LocalStore()
        return AppEnvironment(
            auth: LiveAuthService(client: client),
            profiles: LiveProfileService(client: client),
            social: LiveSocialService(client: client),
            moderation: LiveModerationService(client: client),
            bars: LiveBarService(client: client),
            scans: LiveScanService(client: client),
            groups: LiveGroupService(client: client),
            competitions: LiveCompetitionService(client: client),
            events: events,
            photos: LivePhotoService(client: client),
            health: LiveHealthCheckService(baseURL: Config.supabaseURL, apiKey: Config.supabaseAnonKey),
            appVersions: LiveAppVersionService(client: client),
            location: LiveLocationService(),
            store: store,
            reminders: EventReminders(events: events, service: LiveReminderService(), store: store)
        )
    }

    /// For previews and tests. Never touches the network or `Config`.
    static func mock(
        auth: any AuthService = MockAuthService(),
        profiles: any ProfileService = MockProfileService(),
        social: any SocialService = MockSocialService(),
        moderation: any ModerationService = MockModerationService(),
        bars: any BarService = MockBarService(),
        scans: any ScanService = MockScanService(),
        groups: any GroupService = MockGroupService(),
        competitions: any CompetitionService = MockCompetitionService(),
        events: any EventService = MockEventService(),
        photos: any PhotoService = MockPhotoService(),
        health: any HealthCheckService = MockHealthCheckService(),
        appVersions: any AppVersionService = MockAppVersionService(),
        location: any LocationService = MockLocationService(),
        store: LocalStore = .ephemeral(),
        reminders: any ReminderService = MockReminderService(),
        currentVersion: AppVersion? = .current
    ) -> AppEnvironment {
        AppEnvironment(
            auth: auth,
            profiles: profiles,
            social: social,
            moderation: moderation,
            bars: bars,
            scans: scans,
            groups: groups,
            competitions: competitions,
            events: events,
            photos: photos,
            health: health,
            appVersions: appVersions,
            location: location,
            store: store,
            reminders: EventReminders(events: events, service: reminders, store: store),
            currentVersion: currentVersion
        )
    }

    /// A signed-in mock user who already has `Profile.sample`.
    static func mockSignedIn() -> AppEnvironment {
        mock(
            auth: MockAuthService(session: AuthSession(userId: Profile.sample.id, email: "wouter@example.com")),
            profiles: MockProfileService(profiles: [.sample])
        )
    }
}

extension View {
    /// Injects a mock environment. Use in every `#Preview`.
    func previewEnvironment(_ environment: AppEnvironment = .mock()) -> some View {
        self.environment(environment)
    }
}
