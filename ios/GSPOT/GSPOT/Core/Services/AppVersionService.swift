import Foundation
import Supabase

/// The oldest app version still allowed to run, set by founders in the portal (`min_app_version`, 21 Nov 2026).
protocol AppVersionService: AnyObject {
    /// Throws when the backend can't be reached; the caller keeps what it knew before.
    func minimumVersion() async throws -> AppVersion?
}

final class LiveAppVersionService: AppVersionService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func minimumVersion() async throws -> AppVersion? {
        let value: String = try await client.rpc("min_app_version").execute().value
        return AppVersion(value)
    }
}

/// For previews and tests.
final class MockAppVersionService: AppVersionService {
    var minimum: AppVersion?

    init(minimum: AppVersion? = AppVersion("1.0.0")) {
        self.minimum = minimum
    }

    func minimumVersion() async throws -> AppVersion? {
        minimum
    }
}
