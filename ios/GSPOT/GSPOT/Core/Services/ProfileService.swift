import Supabase

/// Own profile, username availability and profile stats. Implemented in phase 02.
protocol ProfileService: AnyObject {}

final class LiveProfileService: ProfileService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockProfileService: ProfileService {}
