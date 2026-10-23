import Foundation
import Supabase

nonisolated enum CompetitionServiceError: LocalizedError, Equatable {
    case network
    case notMember
    /// The crew already has an active or upcoming competition.
    case alreadyActive
    case startsInPast
    case endsBeforeStart
    /// A field failed a check (title, prize, `top_n`, `min_nights`).
    case invalid
    /// Not the creator, or the competition already started.
    case notAllowed
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .notMember: "You're no longer in this crew."
        case .alreadyActive: "This crew already has a competition running. Wait for it to end first."
        case .startsInPast: "The start can't be in the past."
        case .endsBeforeStart: "The end has to come after the start."
        case .invalid: "Check the title, prize and nights, then try again."
        case .notAllowed: "Only the creator can change this, and only before it starts."
        case .unknown(let message): message
        }
    }
}

/// Competitions, their standings and the scans that counted.
protocol CompetitionService: AnyObject {
    func create(_ competition: NewCompetition) async throws(CompetitionServiceError) -> Competition
    func update(id: UUID, _ update: CompetitionUpdate) async throws(CompetitionServiceError) -> Competition
    func delete(id: UUID) async throws(CompetitionServiceError)
    /// The crew's active or upcoming competition.
    func current(crewId: UUID) async throws(CompetitionServiceError) -> Competition?
    /// Ended competitions with their winners, newest first.
    func past(crewId: UUID) async throws(CompetitionServiceError) -> [PastCompetition]
    func standings(competitionId: UUID) async throws(CompetitionServiceError) -> [Standing]
    /// A member's scans that counted: scored, at a bar, inside the window. Newest first.
    func countedScans(competition: Competition, userId: UUID) async throws(CompetitionServiceError) -> [Scan]
}

final class LiveCompetitionService: CompetitionService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func create(_ competition: NewCompetition) async throws(CompetitionServiceError) -> Competition {
        do {
            return try await client.rpc("create_competition", params: competition).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func update(id: UUID, _ update: CompetitionUpdate) async throws(CompetitionServiceError) -> Competition {
        do {
            // RLS filters out a forbidden update without an error, so ask for the row back to tell.
            let rows: [Competition] = try await client.from("competitions")
                .update(update)
                .eq("id", value: id)
                .select()
                .execute()
                .value
            guard let row = rows.first else { throw CompetitionServiceError.notAllowed }
            return row
        } catch let error as CompetitionServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func delete(id: UUID) async throws(CompetitionServiceError) {
        do {
            let rows: [Competition] = try await client.from("competitions")
                .delete()
                .eq("id", value: id)
                .select()
                .execute()
                .value
            if rows.isEmpty { throw CompetitionServiceError.notAllowed }
        } catch let error as CompetitionServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func current(crewId: UUID) async throws(CompetitionServiceError) -> Competition? {
        do {
            let rows: [Competition] = try await client.from("competitions")
                .select()
                .eq("group_id", value: crewId)
                .gt("ends_at", value: ISO8601DateFormatter().string(from: .now))
                .order("starts_at")
                .limit(1)
                .execute()
                .value
            return rows.first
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
                .eq("at_bar", value: true)
                .gte("created_at", value: formatter.string(from: competition.startsAt))
                .lt("created_at", value: formatter.string(from: competition.endsAt))
                .order("created_at", ascending: false)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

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
            case "competition_already_active": return .alreadyActive
            case "starts_in_past": return .startsInPast
            case "ends_before_start": return .endsBeforeStart
            case "invalid_top_n", "invalid_min_nights", "invalid_competition", "profile_required": return .invalid
            default:
                // A direct update that breaks a check or overlaps another competition.
                if postgrest.code == "23514" { return .invalid }
                if postgrest.code == "23P01" { return .alreadyActive }
                if postgrest.code == "42501" { return .notAllowed }
                return .unknown(postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests. Keeps one current competition and a fixed set of past ones.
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

    func create(_ competition: NewCompetition) async throws(CompetitionServiceError) -> Competition {
        try await simulate()
        if let currentCompetition, currentCompetition.endsAt > .now { throw .alreadyActive }
        let created = Competition(
            id: UUID(), groupId: competition.groupId, title: competition.title, prizeText: competition.prizeText,
            startsAt: competition.startsAt ?? .now, endsAt: competition.endsAt, topN: competition.topN,
            minNights: competition.minNights, createdBy: Profile.sample.id, createdAt: .now
        )
        currentCompetition = created
        return created
    }

    func update(id: UUID, _ update: CompetitionUpdate) async throws(CompetitionServiceError) -> Competition {
        try await simulate()
        guard var competition = currentCompetition, competition.id == id else { throw .notAllowed }
        competition.title = update.title
        competition.prizeText = update.prizeText
        competition.startsAt = update.startsAt
        competition.endsAt = update.endsAt
        competition.topN = update.topN
        competition.minNights = update.minNights
        currentCompetition = competition
        return competition
    }

    func delete(id: UUID) async throws(CompetitionServiceError) {
        try await simulate()
        if currentCompetition?.id == id { currentCompetition = nil }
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

    private func simulate() async throws(CompetitionServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
