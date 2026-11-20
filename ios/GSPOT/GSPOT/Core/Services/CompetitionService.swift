import Foundation
import Supabase

nonisolated enum CompetitionServiceError: LocalizedError, Equatable {
    case network
    case notMember
    /// `duel_already_open`.
    case duelOpen
    /// `duel_not_pending` or `duel_not_found`: answered, taken back or lapsed meanwhile.
    case duelGone
    /// `invalid_opponent`, `invalid_duel_length` or `not_allowed`.
    case invalid
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .notMember: "You're no longer in this crew."
        case .duelOpen: "You two already have a duel open. Finish that one first."
        case .duelGone: "That challenge was already answered, taken back or has lapsed."
        case .invalid: "That duel isn't possible. Pull to refresh and try again."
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
    /// A member's scans that counted: scored, for this crew or all crews, inside the window. Newest first.
    func countedScans(competition: Competition, userId: UUID) async throws(CompetitionServiceError) -> [Scan]

    // Duels: best single split within the window wins.
    /// Open challenges, running duels and ones decided in the last 14 days (`crew_duels`).
    func duels(crewId: UUID) async throws(CompetitionServiceError) -> [Duel]
    func challenge(crewId: UUID, opponentId: UUID, length: DuelLength) async throws(CompetitionServiceError)
    /// The opponent accepts (the clock starts) or declines.
    func respond(duelId: UUID, accept: Bool) async throws(CompetitionServiceError)
    /// The challenger takes back an unanswered challenge.
    func cancelDuel(id: UUID) async throws(CompetitionServiceError)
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
            return try await client.from("scans")
                .select("*, bars(name)")
                .eq("user_id", value: userId)
                .eq("status", value: ScanStatus.scored.rawValue)
                // Since phase 11: at a bar or not, for this crew or for all crews (counts_for_group null).
                .or("counts_for_group.is.null,counts_for_group.eq.\(competition.groupId.uuidString.lowercased())")
                .gte("created_at", value: formatter.string(from: competition.startsAt))
                .lt("created_at", value: formatter.string(from: competition.endsAt))
                .order("created_at", ascending: false)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func duels(crewId: UUID) async throws(CompetitionServiceError) -> [Duel] {
        do {
            return try await client.rpc("crew_duels", params: PastParams(forGroup: crewId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func challenge(crewId: UUID, opponentId: UUID, length: DuelLength) async throws(CompetitionServiceError) {
        do {
            try await client.rpc("create_duel", params: ChallengeParams(forGroup: crewId, opponent: opponentId, length: length)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func respond(duelId: UUID, accept: Bool) async throws(CompetitionServiceError) {
        do {
            try await client.rpc("respond_duel", params: RespondParams(duelId: duelId, accept: accept)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func cancelDuel(id: UUID) async throws(CompetitionServiceError) {
        do {
            try await client.rpc("cancel_duel", params: ["duel_id": id]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct ChallengeParams: Encodable, Sendable {
        let forGroup: UUID
        let opponent: UUID
        let length: DuelLength

        enum CodingKeys: String, CodingKey {
            case forGroup = "for_group"
            case opponent
            case length
        }
    }

    private nonisolated struct RespondParams: Encodable, Sendable {
        let duelId: UUID
        let accept: Bool

        enum CodingKeys: String, CodingKey {
            case duelId = "duel_id"
            case accept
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
            case "duel_already_open": return .duelOpen
            case "duel_not_pending", "duel_not_found": return .duelGone
            case "invalid_opponent", "invalid_duel_length", "not_allowed", "profile_required": return .invalid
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
    var latency: Duration
    var failure: CompetitionServiceError?

    init(
        current: Competition? = .sample,
        past: [PastCompetition] = PastCompetition.samples,
        standings: [Standing] = Standing.samples,
        scans: [Scan] = Scan.historySamples.filter(\.atBar),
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

    var duelRows: [Duel] = Duel.samples

    func duels(crewId: UUID) async throws(CompetitionServiceError) -> [Duel] {
        try await simulate()
        return duelRows
    }

    func challenge(crewId: UUID, opponentId: UUID, length: DuelLength) async throws(CompetitionServiceError) {
        try await simulate()
        let me = Profile.sample.id
        if duelRows.contains(where: { $0.involves(me) && $0.involves(opponentId) && [.pending, .running].contains($0.phase()) }) {
            throw .duelOpen
        }
        duelRows.insert(Duel(
            id: UUID(), groupId: crewId, challengerId: me, opponentId: opponentId, length: length, status: "pending",
            createdAt: .now, startsAt: nil, endsAt: nil, challengerBest: nil, opponentBest: nil, winnerId: nil
        ), at: 0)
    }

    func respond(duelId: UUID, accept: Bool) async throws(CompetitionServiceError) {
        try await simulate()
        guard let index = duelRows.firstIndex(where: { $0.id == duelId }) else { throw .duelGone }
        let d = duelRows[index]
        duelRows[index] = Duel(
            id: d.id, groupId: d.groupId, challengerId: d.challengerId, opponentId: d.opponentId, length: d.length,
            status: accept ? "accepted" : "declined", createdAt: d.createdAt, startsAt: accept ? .now : nil,
            endsAt: accept ? .now.addingTimeInterval(d.length == .day ? 86_400 : 86_400 * 7) : nil,
            challengerBest: nil, opponentBest: nil, winnerId: nil
        )
    }

    func cancelDuel(id: UUID) async throws(CompetitionServiceError) {
        try await simulate()
        duelRows.removeAll { $0.id == id }
    }

    private func simulate() async throws(CompetitionServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
