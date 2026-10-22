import Supabase

/// Bars on the map, nearest bars, adding bars and crew highlights. Implemented in phase 03.
protocol BarService: AnyObject {}

final class LiveBarService: BarService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockBarService: BarService {}
