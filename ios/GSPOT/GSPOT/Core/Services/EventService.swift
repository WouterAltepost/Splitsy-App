import Supabase

/// Events, RSVPs and local reminders. Implemented in phase 06.
protocol EventService: AnyObject {}

final class LiveEventService: EventService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockEventService: EventService {}
