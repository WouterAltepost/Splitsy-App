import Foundation
import Supabase

nonisolated enum ModerationServiceError: LocalizedError, Equatable {
    case network
    case rateLimited
    /// Gone, or not visible to you anymore.
    case notFound
    /// Another founder handled it first.
    case alreadyHandled
    case notAllowed
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .rateLimited: "That's a lot of reports for one day. Try again tomorrow."
        case .notFound: "That's no longer here."
        case .alreadyHandled: "Someone already handled this report."
        case .notAllowed: "Only founders can do that."
        case .unknown(let message): message
        }
    }
}

/// Reporting content, blocks, founder notices and the founders' report queue (phase 09).
protocol ModerationService: AnyObject {
    /// Reports a split, profile photo, crew or plan (`report_content`); it's hidden for you at once.
    /// A `.profile` report goes through `report_user`.
    func report(_ kind: ReportKind, targetId: UUID, reason: UserReportReason, note: String?) async throws(ModerationServiceError)
    func hiddenContent() async throws(ModerationServiceError) -> [ContentHide]
    func blockedPeople() async throws(ModerationServiceError) -> [BlockedPerson]
    /// Unseen messages from the founders.
    func notices() async throws(ModerationServiceError) -> [UserNotice]
    func markNoticesSeen(_ ids: [UUID]) async throws(ModerationServiceError)
    /// Founders only: open reports, for the Settings badge.
    func openReportCount() async throws(ModerationServiceError) -> Int
    /// Founders only: every open report, oldest first.
    func queue() async throws(ModerationServiceError) -> [ModerationReport]
    func resolve(_ report: ModerationReport, decision: ModerationDecision, message: String?) async throws(ModerationServiceError)
}

final class LiveModerationService: ModerationService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func report(_ kind: ReportKind, targetId: UUID, reason: UserReportReason, note: String?) async throws(ModerationServiceError) {
        do {
            if kind == .profile {
                try await client.rpc("report_user", params: UserParams(target: targetId, reason: reason.rawValue, note: note)).execute()
            } else {
                try await client.rpc("report_content", params: ContentParams(
                    kind: kind.rawValue, target: targetId, reason: reason.rawValue, note: note
                )).execute()
            }
        } catch {
            throw Self.map(error)
        }
    }

    func hiddenContent() async throws(ModerationServiceError) -> [ContentHide] {
        do {
            return try await client.from("content_hides").select("kind, target_id, photo_path").execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func blockedPeople() async throws(ModerationServiceError) -> [BlockedPerson] {
        do {
            return try await client.rpc("my_blocks").execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func notices() async throws(ModerationServiceError) -> [UserNotice] {
        do {
            return try await client.from("user_notices")
                .select("id, kind, message, created_at")
                .is("seen_at", value: nil)
                .order("created_at")
                .limit(10)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func markNoticesSeen(_ ids: [UUID]) async throws(ModerationServiceError) {
        do {
            try await client.rpc("mark_notices_seen", params: ["ids": ids]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func openReportCount() async throws(ModerationServiceError) -> Int {
        do {
            return try await client.rpc("admin_open_report_count").execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func queue() async throws(ModerationServiceError) -> [ModerationReport] {
        do {
            let response: QueueResponse = try await client.functions.invoke(
                "moderate",
                options: FunctionInvokeOptions(method: .post, body: ["action": "list"]),
                decoder: PostgrestClient.Configuration.jsonDecoder
            )
            return response.reports
        } catch {
            throw Self.map(error)
        }
    }

    func resolve(_ report: ModerationReport, decision: ModerationDecision, message: String?) async throws(ModerationServiceError) {
        do {
            try await client.functions.invoke("moderate", options: FunctionInvokeOptions(method: .post, body: ResolveBody(
                reportType: report.reportType, reportId: report.id, decision: decision.rawValue, message: message
            )))
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct UserParams: Encodable, Sendable {
        let target: UUID
        let reason: String
        let note: String?
    }

    private nonisolated struct ContentParams: Encodable, Sendable {
        let kind: String
        let target: UUID
        let reason: String
        let note: String?
    }

    private nonisolated struct QueueResponse: Decodable, Sendable {
        let reports: [ModerationReport]
        enum CodingKeys: String, CodingKey { case reports }
    }

    private nonisolated struct ResolveBody: Encodable, Sendable {
        let action = "resolve"
        let reportType: String
        let reportId: UUID
        let decision: String
        let message: String?

        enum CodingKeys: String, CodingKey {
            case action
            case reportType = "report_type"
            case reportId = "report_id"
            case decision
            case message
        }
    }

    private static func map(_ error: any Error) -> ModerationServiceError {
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.message {
            case "rate_limited": return .rateLimited
            case "not_found": return .notFound
            case "not_allowed": return .notAllowed
            default: return .unknown(postgrest.message)
            }
        }
        if case FunctionsError.httpError(let code, _) = error {
            switch code {
            case 403: return .notAllowed
            case 404: return .notFound
            case 409: return .alreadyHandled
            default: return .unknown("Something went wrong. Try again.")
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests.
final class MockModerationService: ModerationService {
    var hides: [ContentHide] = []
    var blocked: [BlockedPerson]
    var pendingNotices: [UserNotice]
    var reports: [ModerationReport]
    var latency: Duration
    var failure: ModerationServiceError?

    init(
        blocked: [BlockedPerson] = BlockedPerson.samples,
        notices: [UserNotice] = [],
        reports: [ModerationReport] = ModerationReport.samples,
        latency: Duration = .milliseconds(400),
        failure: ModerationServiceError? = nil
    ) {
        self.blocked = blocked
        self.pendingNotices = notices
        self.reports = reports
        self.latency = latency
        self.failure = failure
    }

    func report(_ kind: ReportKind, targetId: UUID, reason: UserReportReason, note: String?) async throws(ModerationServiceError) {
        try await simulate()
        if kind != .profile { hides.append(ContentHide(kind: kind, targetId: targetId, photoPath: nil)) }
    }

    func hiddenContent() async throws(ModerationServiceError) -> [ContentHide] {
        try await simulate()
        return hides
    }

    func blockedPeople() async throws(ModerationServiceError) -> [BlockedPerson] {
        try await simulate()
        return blocked
    }

    func notices() async throws(ModerationServiceError) -> [UserNotice] {
        try await simulate()
        return pendingNotices
    }

    func markNoticesSeen(_ ids: [UUID]) async throws(ModerationServiceError) {
        pendingNotices.removeAll { ids.contains($0.id) }
    }

    func openReportCount() async throws(ModerationServiceError) -> Int {
        try await simulate()
        return reports.count
    }

    func queue() async throws(ModerationServiceError) -> [ModerationReport] {
        try await simulate()
        return reports
    }

    func resolve(_ report: ModerationReport, decision: ModerationDecision, message: String?) async throws(ModerationServiceError) {
        try await simulate()
        reports.removeAll { $0.id == report.id }
    }

    private func simulate() async throws(ModerationServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
