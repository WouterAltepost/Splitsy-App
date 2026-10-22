import Foundation

/// A trivial round trip to the backend, used by the DEBUG "Ping Supabase" button.
protocol HealthCheckService: AnyObject {
    /// Returns the round-trip time, or throws when the backend can't be reached.
    func ping() async throws -> Duration
}

enum HealthCheckError: LocalizedError {
    case unexpectedStatus(Int)

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let code): "Supabase answered with HTTP \(code)."
        }
    }
}

/// Calls the auth health endpoint. It needs no schema and no session, only the publishable key.
final class LiveHealthCheckService: HealthCheckService {
    private let baseURL: URL
    private let apiKey: String
    private let session: URLSession

    init(baseURL: URL, apiKey: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.session = session
    }

    func ping() async throws -> Duration {
        var request = URLRequest(url: baseURL.appending(path: "auth/v1/health"))
        request.setValue(apiKey, forHTTPHeaderField: "apikey")
        request.timeoutInterval = 10

        let clock = ContinuousClock()
        let start = clock.now
        let (_, response) = try await session.data(for: request)
        let elapsed = start.duration(to: clock.now)

        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw HealthCheckError.unexpectedStatus(status) }
        return elapsed
    }
}

final class MockHealthCheckService: HealthCheckService {
    private let result: Result<Duration, any Error>

    init(result: Result<Duration, any Error> = .success(.milliseconds(84))) {
        self.result = result
    }

    func ping() async throws -> Duration {
        try await Task.sleep(for: .milliseconds(600))
        return try result.get()
    }
}
