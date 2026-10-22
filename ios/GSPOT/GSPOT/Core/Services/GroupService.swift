import Supabase

/// Crews: create, join by code, leave, members and recent splits. Implemented in phase 05.
protocol GroupService: AnyObject {}

final class LiveGroupService: GroupService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockGroupService: GroupService {}
