import Supabase

/// Competitions and their standings. Implemented in phase 05.
protocol CompetitionService: AnyObject {}

final class LiveCompetitionService: CompetitionService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockCompetitionService: CompetitionService {}
