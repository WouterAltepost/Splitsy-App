import Foundation
import Supabase

nonisolated enum CompetitionServiceError: LocalizedError, Equatable {
    case network
    case notMember
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .notMember: "You're no longer in this crew."
        case .unknown(let message): message
        }
    }
}

/// A crew's rounds (`competitions` rows), their standings and the scans that counted. The server starts and
/// names rounds; the app only reads them.
protocol CompetitionService: AnyObject {
    /// The crew's running round, started first if one was due (`ensure_current_round`).
    func current(crewId: UUID) async throws(CompetitionServiceError) -> Competition?
    /// Ended rounds with their winners, newest first.
    func past(crewId: UUID) async throws(CompetitionServiceError) -> [PastCompetition]
    func standings(competitionId: UUID) async throws(CompetitionServiceError) -> [Standing]
    /// A member's scans that counted: scored, for this crew or all crews, inside the window and after they joined.
    /// Newest first.
    func countedScans(competition: Competition, userId: UUID) async throws(CompetitionServiceError) -> [Scan]
    /// Everyone on Splitsy, ranked by the month's total points: the top 100 plus your own row (feedback round 7).
    func globalLeaderboard(month: LeaderboardMonth) async throws(CompetitionServiceError) -> [GlobalStanding]
    // Duels were archived on 20 Nov 2026 (phase 11): no duel calls any more.
}

final class LiveCompetitionService: CompetitionService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func current(crewId: UUID) async throws(CompetitionServiceError) -> Competition? {
        do {
            return try await client.rpc("ensure_current_round", params: PastParams(forGroup: crewId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func past(crewId: UUID) async throws(CompetitionServiceError) -> [PastCompetition] {
        do {
            return try await client.rpc("group_past_competitions", params: PastParams(forGroup: crewId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func standings(competitionId: UUID) async throws(CompetitionServiceError) -> [Standing] {
        do {
            return try await client.rpc("competition_standings", params: CompetitionParams(competitionId: competitionId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func countedScans(competition: Competition, userId: UUID) async throws(CompetitionServiceError) -> [Scan] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        do {
            // Since 23 Nov 2026 a round only counts splits made after the member joined the crew.
            let membership: [JoinedRow] = try await client.from("group_members")
                .select("joined_at")
                .eq("group_id", value: competition.groupId)
                .eq("user_id", value: userId)
                .limit(1)
                .execute()
                .value
            let since = max(competition.startsAt, membership.first?.joinedAt ?? competition.startsAt)
            return try await client.from("scans")
                .select("*, bars(name)")
                .eq("user_id", value: userId)
                .eq("status", value: ScanStatus.scored.rawValue)
                // Since phase 11: at a bar or not, for this crew or for all crews (counts_for_group null).
                .or("counts_for_group.is.null,counts_for_group.eq.\(competition.groupId.uuidString.lowercased())")
                .gte("created_at", value: formatter.string(from: since))
                .lt("created_at", value: formatter.string(from: competition.endsAt))
                .order("created_at", ascending: false)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct JoinedRow: Decodable, Sendable {
        let joinedAt: Date

        enum CodingKeys: String, CodingKey {
            case joinedAt = "joined_at"
        }
    }

    func globalLeaderboard(month: LeaderboardMonth) async throws(CompetitionServiceError) -> [GlobalStanding] {
        do {
            return try await client.rpc("global_leaderboard", params: MonthParams(monthStart: month.firstDay())).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct MonthParams: Encodable, Sendable {
        let monthStart: String?

        enum CodingKeys: String, CodingKey {
            case monthStart = "month_start"
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(monthStart, forKey: .monthStart)
        }
    }

    /// `for_group`, for `ensure_current_round` and `group_past_competitions`.
    private nonisolated struct PastParams: Encodable, Sendable {
        let forGroup: UUID

        enum CodingKeys: String, CodingKey {
            case forGroup = "for_group"
        }
    }

    private nonisolated struct CompetitionParams: Encodable, Sendable {
        let competitionId: UUID

        enum CodingKeys: String, CodingKey {
            case competitionId = "competition_id"
        }
    }

    private static func map(_ error: any Error) -> CompetitionServiceError {
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.message {
            case "not_a_member": return .notMember
            default: return .unknown(ModerationCopy.message(for: postgrest.message) ?? postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests. Keeps one running round and a fixed set of past ones.
final class MockCompetitionService: CompetitionService {
    var currentCompetition: Competition?
    var pastCompetitions: [PastCompetition]
    var standingsRows: [Standing]
    var scans: [Scan]
    var global: [GlobalStanding] = GlobalStanding.samples
    var latency: Duration
    var failure: CompetitionServiceError?

    init(
        current: Competition? = .sample,
        past: [PastCompetition] = PastCompetition.samples,
        standings: [Standing] = Standing.samples,
        scans: [Scan] = Scan.historySamples,
        latency: Duration = .milliseconds(400),
        failure: CompetitionServiceError? = nil
    ) {
        self.currentCompetition = current
        self.pastCompetitions = past
        self.standingsRows = standings
        self.scans = scans
        self.latency = latency
        self.failure = failure
    }

    func current(crewId: UUID) async throws(CompetitionServiceError) -> Competition? {
        try await simulate()
        return currentCompetition
    }

    func past(crewId: UUID) async throws(CompetitionServiceError) -> [PastCompetition] {
        try await simulate()
        return pastCompetitions
    }

    func standings(competitionId: UUID) async throws(CompetitionServiceError) -> [Standing] {
        try await simulate()
        return standingsRows
    }

    func countedScans(competition: Competition, userId: UUID) async throws(CompetitionServiceError) -> [Scan] {
        try await simulate()
        return scans
    }

    func globalLeaderboard(month: LeaderboardMonth) async throws(CompetitionServiceError) -> [GlobalStanding] {
        try await simulate()
        return global
    }

    private func simulate() async throws(CompetitionServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
