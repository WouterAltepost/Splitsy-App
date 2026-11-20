import Foundation
import Supabase
import UIKit

nonisolated enum ScanServiceError: LocalizedError, Equatable {
    case network
    /// The photo couldn't be turned into a JPEG.
    case badImage
    /// `score-scan` couldn't reach the model (502). The same `client_scan_id` can be retried.
    case scoringUnavailable
    case notSignedIn
    case profileRequired
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .badImage: "That photo couldn't be read. Take another one."
        case .scoringUnavailable: "Scoring is busy right now. Try again in a moment."
        case .notSignedIn: "You've been signed out. Sign in and try again."
        case .profileRequired: "Finish setting up your profile first."
        case .unknown(let message): message
        }
    }
}

nonisolated enum ScoreOutcome: Equatable, Sendable {
    case scored(Scan, ScanDisplay?, cooldownUntil: Date?)
    case rejected(Scan)
    /// 429: on cooldown or out of attempts for tonight.
    case limited(until: Date, isNightlyLimit: Bool)
    /// 503 `scoring_paused`: the month's scoring budget is used up. Nothing was stored or counted.
    case paused(until: Date)
}

/// Photo upload, `score-scan`, scan history and scan photos.
protocol ScanService: AnyObject {
    /// Upright, at most 2576 px on the long edge and 3.6 MP, JPEG quality 0.8. Runs off the main thread.
    func prepareJPEG(_ image: UIImage) async throws(ScanServiceError) -> Data
    /// Uploads to `scans/<user>/<client_scan_id>.jpg`. An upload that already exists counts as done.
    func upload(_ jpeg: Data, clientScanId: UUID, userId: UUID) async throws(ScanServiceError) -> String
    func score(_ request: ScoreRequest) async throws(ScanServiceError) -> ScoreOutcome
    /// Cooldown and attempts left, before a photo is taken.
    func allowance() async throws(ScanServiceError) -> ScanAllowance
    /// The user's scored scans, newest first, with bar names.
    func myScans(userId: UUID) async throws(ScanServiceError) -> [Scan]
    func scan(id: UUID) async throws(ScanServiceError) -> Scan?
    /// A scan photo decoded to at most `maxPixelSize` on the long edge (`ScanPhotoCache`), cached by storage key.
    func photo(for scan: Scan, maxPixelSize: CGFloat) async throws(ScanServiceError) -> UIImage
    /// Which crew one of your own scored splits counts for (`set_scan_crew`, phase 11). Nil = all your crews.
    func setCrew(scanId: UUID, groupId: UUID?) async throws(ScanServiceError)
}

/// Shared by the live and mock services. Resizing and encoding a 12 MP photo takes long enough to stutter
/// the analysing animation, so it never runs on the main actor.
nonisolated enum ScanJPEG {
    /// The largest image the scoring model reads at full detail: 2576 px on the long edge and about
    /// 3.75 megapixels. Anything bigger is scaled down by the API anyway; staying just under keeps every pixel.
    /// The G is often only a few percent of the photo's height, so these pixels matter for the measurement.
    static let maxLongEdge: CGFloat = 2576
    static let maxPixels: CGFloat = 3_600_000
    static let quality: CGFloat = 0.8

    /// Drawing through a renderer bakes in the orientation.
    @concurrent
    static func render(_ image: UIImage) async throws(ScanServiceError) -> Data {
        let longEdge = max(image.size.width, image.size.height)
        let area = image.size.width * image.size.height
        guard longEdge > 0, area > 0 else { throw .badImage }
        let scale = min(1, maxLongEdge / longEdge, (maxPixels / area).squareRoot())
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = resized.jpegData(compressionQuality: quality) else { throw .badImage }
        return data
    }
}

final class LiveScanService: ScanService {
    private let client: SupabaseClient
    private var signedURLs: [String: (url: URL, expires: Date)] = [:]

    /// Signed photo URLs live this long; the cache drops them a minute early.
    private static let signedURLLifetime = 3_600
    /// Two model attempts of up to 30 s each, plus upload and database time.
    private static let scoreTimeout: TimeInterval = 90
    private static let bucket = "scans"

    init(client: SupabaseClient) {
        self.client = client
    }

    func prepareJPEG(_ image: UIImage) async throws(ScanServiceError) -> Data {
        try await ScanJPEG.render(image)
    }

    func upload(_ jpeg: Data, clientScanId: UUID, userId: UUID) async throws(ScanServiceError) -> String {
        let key = "\(userId.uuidString.lowercased())/\(clientScanId.uuidString.lowercased()).jpg"
        do {
            try await client.storage.from(Self.bucket).upload(
                key,
                data: jpeg,
                options: FileOptions(contentType: "image/jpeg", upsert: false)
            )
        } catch let error as StorageError where error.statusCode == "409" || error.error == "Duplicate" {
            // A retry after a lost response: the photo is already there.
        } catch {
            throw Self.map(error)
        }
        return "\(Self.bucket)/\(key)"
    }

    func score(_ request: ScoreRequest) async throws(ScanServiceError) -> ScoreOutcome {
        let decoder = PostgrestClient.Configuration.jsonDecoder
        do {
            let response: ScoreResponse = try await client.functions.invoke(
                "score-scan",
                options: FunctionInvokeOptions(body: request, timeoutInterval: Self.scoreTimeout),
                decoder: decoder
            )
            switch response.scan.status {
            case .scored: return .scored(response.scan, response.display, cooldownUntil: response.cooldownUntil)
            case .rejected: return .rejected(response.scan)
            case .failed: throw ScanServiceError.scoringUnavailable
            }
        } catch FunctionsError.httpError(let code, let data) {
            switch code {
            case 429:
                guard let limit = try? decoder.decode(RateLimitResponse.self, from: data) else {
                    throw .unknown("Too many scans. Try again later.")
                }
                return .limited(
                    until: .now.addingTimeInterval(TimeInterval(limit.retryAfterSeconds)),
                    isNightlyLimit: limit.reason == "nightly_limit"
                )
            case 503:
                if let paused = try? decoder.decode(PausedResponse.self, from: data), paused.error == "scoring_paused" {
                    return .paused(until: paused.resumesAt)
                }
                throw .scoringUnavailable
            case 502, 504: throw .scoringUnavailable
            case 401: throw .notSignedIn
            default: throw Self.functionError(data)
            }
        } catch let error as ScanServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func allowance() async throws(ScanServiceError) -> ScanAllowance {
        do {
            return try await client.functions.invoke(
                "score-scan",
                options: FunctionInvokeOptions(body: PreflightRequest(timezone: TimeZone.current.identifier)),
                decoder: PostgrestClient.Configuration.jsonDecoder
            )
        } catch FunctionsError.httpError(let code, let data) {
            throw code == 401 ? .notSignedIn : Self.functionError(data)
        } catch {
            throw Self.map(error)
        }
    }

    func myScans(userId: UUID) async throws(ScanServiceError) -> [Scan] {
        do {
            return try await client.from("scans")
                .select("*, bars(name)")
                .eq("user_id", value: userId)
                .eq("status", value: ScanStatus.scored.rawValue)
                .order("created_at", ascending: false)
                .limit(200)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func scan(id: UUID) async throws(ScanServiceError) -> Scan? {
        do {
            let rows: [Scan] = try await client.from("scans")
                .select("*, bars(name)")
                .eq("id", value: id)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch {
            throw Self.map(error)
        }
    }

    func photo(for scan: Scan, maxPixelSize: CGFloat) async throws(ScanServiceError) -> UIImage {
        do {
            return try await ScanPhotoCache.shared.image(forKey: scan.storageKey, maxPixelSize: maxPixelSize) {
                try await self.signedURL(for: scan)
            }
        } catch {
            throw Self.map(error)
        }
    }

    func setCrew(scanId: UUID, groupId: UUID?) async throws(ScanServiceError) {
        do {
            try await client.rpc("set_scan_crew", params: SetCrewParams(scanId: scanId, groupId: groupId)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct SetCrewParams: Encodable, Sendable {
        let scanId: UUID
        let groupId: UUID?

        enum CodingKeys: String, CodingKey {
            case scanId = "scan_id"
            case groupId = "group_id"
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(scanId, forKey: .scanId)
            // An explicit null: "all my crews".
            try container.encode(groupId, forKey: .groupId)
        }
    }

    /// Only for fetching a photo that isn't cached yet. Signed URLs are cached until shortly before they expire.
    private func signedURL(for scan: Scan) async throws(ScanServiceError) -> URL {
        let key = scan.storageKey
        if let cached = signedURLs[key], cached.expires > .now { return cached.url }
        do {
            let url = try await client.storage.from(Self.bucket).createSignedURL(path: key, expiresIn: Self.signedURLLifetime)
            signedURLs[key] = (url, .now.addingTimeInterval(TimeInterval(Self.signedURLLifetime - 60)))
            return url
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct PreflightRequest: Encodable, Sendable {
        let preflight = true
        let timezone: String

        enum CodingKeys: String, CodingKey {
            case preflight
            case timezone
        }
    }

    private nonisolated struct PausedResponse: Decodable {
        let error: String
        let resumesAt: Date

        enum CodingKeys: String, CodingKey {
            case error
            case resumesAt = "resumes_at"
        }
    }

    private nonisolated struct FunctionErrorBody: Decodable {
        let error: String
        let message: String?

        enum CodingKeys: String, CodingKey {
            case error
            case message
        }
    }

    private static func functionError(_ data: Data) -> ScanServiceError {
        guard let body = try? JSONDecoder().decode(FunctionErrorBody.self, from: data) else {
            return .unknown("Something went wrong. Try again.")
        }
        if body.error == "profile_required" { return .profileRequired }
        return .unknown(body.message ?? body.error)
    }

    private static func map(_ error: any Error) -> ScanServiceError {
        if error is URLError { return .network }
        if let error = error as? ScanServiceError { return error }
        if let postgrest = error as? PostgrestError { return .unknown(postgrest.message) }
        if let storage = error as? StorageError { return .unknown(storage.message) }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests. `outcomes` are returned in order, one per `score` call; the last one repeats.
final class MockScanService: ScanService {
    var outcomes: [Result<ScoreOutcome, ScanServiceError>]
    var history: [Scan]
    var allowanceValue: ScanAllowance
    var latency: Duration
    /// How long `score` "analyses" on top of `latency`.
    var scoreDuration: Duration
    var failure: ScanServiceError?
    private var scoreCalls = 0

    init(
        outcomes: [Result<ScoreOutcome, ScanServiceError>] = [.success(.scored(.sample(), nil, cooldownUntil: .now.addingTimeInterval(1_200)))],
        history: [Scan] = Scan.historySamples,
        allowance: ScanAllowance = ScanAllowance(cooldownUntil: nil, attemptsLeft: 30),
        latency: Duration = .milliseconds(500),
        scoreDuration: Duration = .seconds(2),
        failure: ScanServiceError? = nil
    ) {
        self.outcomes = outcomes
        self.history = history
        self.allowanceValue = allowance
        self.latency = latency
        self.scoreDuration = scoreDuration
        self.failure = failure
    }

    func prepareJPEG(_ image: UIImage) async throws(ScanServiceError) -> Data {
        try await ScanJPEG.render(image)
    }

    func upload(_ jpeg: Data, clientScanId: UUID, userId: UUID) async throws(ScanServiceError) -> String {
        try await simulate()
        return "scans/\(userId.uuidString.lowercased())/\(clientScanId.uuidString.lowercased()).jpg"
    }

    func score(_ request: ScoreRequest) async throws(ScanServiceError) -> ScoreOutcome {
        try await simulate()
        try? await Task.sleep(for: scoreDuration)
        let outcome = outcomes[min(scoreCalls, outcomes.count - 1)]
        scoreCalls += 1
        return try outcome.get()
    }

    func allowance() async throws(ScanServiceError) -> ScanAllowance {
        try await simulate()
        return allowanceValue
    }

    func myScans(userId: UUID) async throws(ScanServiceError) -> [Scan] {
        try await simulate()
        return history
    }

    func scan(id: UUID) async throws(ScanServiceError) -> Scan? {
        try await simulate()
        return history.first { $0.id == id }
    }

    func photo(for scan: Scan, maxPixelSize: CGFloat) async throws(ScanServiceError) -> UIImage {
        try await simulate()
        return SamplePintImage.uiImage
    }

    func setCrew(scanId: UUID, groupId: UUID?) async throws(ScanServiceError) {
        try await simulate()
        if let index = history.firstIndex(where: { $0.id == scanId }) { history[index].countsForGroup = groupId }
    }

    private func simulate() async throws(ScanServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
