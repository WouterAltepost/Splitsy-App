import Observation
import Supabase
import SwiftUI

/// Holds every service. Injected once at the root with `.environment(_:)`;
/// screens read it with `@Environment(AppEnvironment.self)` and hand services to their models.
@Observable
final class AppEnvironment {
    let auth: any AuthService
    let profiles: any ProfileService
    let bars: any BarService
    let scans: any ScanService
    let groups: any GroupService
    let competitions: any CompetitionService
    let events: any EventService
    let health: any HealthCheckService

    init(
        auth: any AuthService,
        profiles: any ProfileService,
        bars: any BarService,
        scans: any ScanService,
        groups: any GroupService,
        competitions: any CompetitionService,
        events: any EventService,
        health: any HealthCheckService
    ) {
        self.auth = auth
        self.profiles = profiles
        self.bars = bars
        self.scans = scans
        self.groups = groups
        self.competitions = competitions
        self.events = events
        self.health = health
    }

    static func live() -> AppEnvironment {
        let client = SupabaseClient.shared
        return AppEnvironment(
            auth: LiveAuthService(client: client),
            profiles: LiveProfileService(client: client),
            bars: LiveBarService(client: client),
            scans: LiveScanService(client: client),
            groups: LiveGroupService(client: client),
            competitions: LiveCompetitionService(client: client),
            events: LiveEventService(client: client),
            health: LiveHealthCheckService(baseURL: Config.supabaseURL, apiKey: Config.supabaseAnonKey)
        )
    }

    /// For previews and tests. Never touches the network or `Config`.
    static func mock(health: any HealthCheckService = MockHealthCheckService()) -> AppEnvironment {
        AppEnvironment(
            auth: MockAuthService(),
            profiles: MockProfileService(),
            bars: MockBarService(),
            scans: MockScanService(),
            groups: MockGroupService(),
            competitions: MockCompetitionService(),
            events: MockEventService(),
            health: health
        )
    }
}

extension View {
    /// Injects a mock environment. Use in every `#Preview`.
    func previewEnvironment(_ environment: AppEnvironment = .mock()) -> some View {
        self.environment(environment)
    }
}
