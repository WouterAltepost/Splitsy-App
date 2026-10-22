import Supabase

/// Photo upload, `score-scan` invocation, scan history and signed URLs. Implemented in phase 04.
protocol ScanService: AnyObject {}

final class LiveScanService: ScanService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockScanService: ScanService {}
