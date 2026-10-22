import Supabase

/// Email OTP sign-in, the current session and session changes. Implemented in phase 02.
protocol AuthService: AnyObject {}

final class LiveAuthService: AuthService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }
}

final class MockAuthService: AuthService {}
