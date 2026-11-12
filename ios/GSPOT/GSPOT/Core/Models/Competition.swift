import Foundation

/// A row of `competitions`: one round of a crew. The server starts rounds and names them ("Round 3"); older
/// rows keep the title they were created with. There's no status column: it follows from the clock (API.md).
nonisolated struct Competition: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let groupId: UUID
    var title: String
    var prizeText: String?
    var startsAt: Date
    var endsAt: Date
    var topN: Int
    var minNights: Int
    let createdBy: UUID?
    let createdAt: Date
    let roundNumber: Int

    enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case title
        case prizeText = "prize_text"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case topN = "top_n"
        case minNights = "min_nights"
        case createdBy = "created_by"
        case createdAt = "created_at"
        case roundNumber = "round_number"
    }

    enum Status: Equatable, Sendable {
        case upcoming, active, ended
    }

    func status(at now: Date = .now) -> Status {
        if now < startsAt { return .upcoming }
        return now < endsAt ? .active : .ended
    }

    /// The prize, or what's at stake without one.
    var prizeLabel: String { CompetitionCopy.prize(prizeText) }
}

/// One row of `competition_standings`.
nonisolated struct Standing: Codable, Hashable, Identifiable, Sendable {
    let userId: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    /// Capped at `top_n` by the server.
    let nightsCounted: Int
    /// The round score: the sum of the best `top_n` nightly bests. Nil without counted nights.
    let points: Int?
    /// Nights ≥ `min_nights`. No longer ranks (2026-11-12): fewer nights already means fewer points.
    let qualified: Bool
    let perfectCount: Int
    let bestScore: Int?
    let rank: Int
    var avatarPath: String? = nil
    /// Counted splits in the round (scored, at a bar). Shown, never ranked on.
    var splitCount: Int = 0

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case nightsCounted = "nights_counted"
        case points
        case qualified
        case perfectCount = "perfect_count"
        case bestScore = "best_score"
        case rank
        case avatarPath = "avatar_path"
        case splitCount = "split_count"
    }

    /// Someone with at least one counted night; only they go on the podium.
    var hasScored: Bool { points != nil }
}

/// A row of `group_past_competitions`: an ended competition and its rank-1 winners (several on a tie).
nonisolated struct PastCompetition: Decodable, Hashable, Identifiable, Sendable {
    let competition: Competition
    let winners: [Winner]

    var id: UUID { competition.id }

    nonisolated struct Winner: Codable, Hashable, Identifiable, Sendable {
        let userId: UUID
        let username: String
        let displayName: String
        let avatarColor: AvatarColor
        let points: Int?
        let qualified: Bool
        var avatarPath: String? = nil

        var id: UUID { userId }

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case username
            case displayName = "display_name"
            case avatarColor = "avatar_color"
            case points
            case qualified
            case avatarPath = "avatar_path"
        }
    }

    enum CodingKeys: String, CodingKey {
        case winners
    }

    init(competition: Competition, winners: [Winner]) {
        self.competition = competition
        self.winners = winners
    }

    init(from decoder: any Decoder) throws {
        // The competition's columns sit flat in the same row as `winners`.
        competition = try Competition(from: decoder)
        winners = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent([Winner].self, forKey: .winners) ?? []
    }
}

/// Display helpers shared by the leaderboard, cards and the celebration.
nonisolated enum CompetitionCopy {
    /// "352", or "–" without counted nights.
    static func points(_ value: Int?) -> String {
        guard let value else { return "–" }
        return value.formatted()
    }

    /// "352 points", "1 point" or "no points yet", for VoiceOver and subtitles.
    static func pointsPhrase(_ value: Int?) -> String {
        guard let value else { return "no points yet" }
        return value == 1 ? "1 point" : "\(points(value)) points"
    }

    /// "3 of 5 nights": the nights that count so far, out of the most that can.
    static func nights(_ standing: Standing, topN: Int) -> String {
        "\(standing.nightsCounted) of \(topN) nights"
    }

    /// "Sam won", "Sam and Noor share the win", or "You won!".
    static func winnerHeadline(_ winners: [PastCompetition.Winner], me: UUID) -> String {
        if winners.count == 1, winners[0].userId == me { return "You won!" }
        if winners.count > 1, winners.contains(where: { $0.userId == me }) { return "You share the win!" }
        let names = winners.map { firstName($0.displayName) }.formatted(.list(type: .and))
        return winners.count == 1 ? "\(names) won" : "\(names) share the win"
    }

    /// The prize text, or "Bragging rights" when the crew plays without one.
    static func prize(_ text: String?) -> String {
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return "Bragging rights" }
        return text
    }

    /// "5 days", "1 day", "3 hours" or "under an hour", for calm subtitles that don't tick.
    static func timeLeft(until target: Date, from now: Date = .now) -> String {
        let seconds = max(0, target.timeIntervalSince(now))
        let days = Int(seconds / 86_400)
        if days >= 2 { return "\(days) days" }
        let hours = Int(seconds / 3_600)
        if hours >= 24 { return "1 day" }
        if hours >= 2 { return "\(hours) hours" }
        if hours == 1 { return "1 hour" }
        return "under an hour"
    }

    static func firstName(_ displayName: String) -> String {
        displayName.split(separator: " ").first.map(String.init) ?? displayName
    }
}

extension Competition {
    /// What the server starts with a new crew, for the mock service.
    static func firstRound(crewId: UUID, prizeText: String?, length: RoundLength) -> Competition {
        Competition(
            id: UUID(), groupId: crewId, title: "Round 1", prizeText: prizeText, startsAt: .now,
            endsAt: .now.addingTimeInterval(length.approximateDuration), topN: length.topN, minNights: length.minNights,
            createdBy: nil, createdAt: .now, roundNumber: 1
        )
    }

    static let sample = Competition(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-0000000000C1")!,
        groupId: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000001")!,
        title: "Round 4",
        prizeText: MarketingMode.pick("Loser buys the first round", marketing: "Loser picks the next bar"),
        startsAt: .now.addingTimeInterval(-86_400 * 6),
        endsAt: .now.addingTimeInterval(86_400 * 2 + 3_600 * 4),
        topN: 5,
        minNights: 3,
        createdBy: nil,
        createdAt: .now.addingTimeInterval(-86_400 * 6),
        roundNumber: 4
    )

    static let endedSample = Competition(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-0000000000C2")!,
        groupId: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000001")!,
        title: "September Showdown",
        prizeText: nil,
        startsAt: .now.addingTimeInterval(-86_400 * 40),
        endsAt: .now.addingTimeInterval(-86_400 * 10),
        topN: 5,
        minNights: 3,
        createdBy: Profile.crewSamples[1].id,
        createdAt: .now.addingTimeInterval(-86_400 * 40),
        roundNumber: 3
    )
}

extension Standing {
    static let samples: [Standing] = {
        let p = Profile.crewSamples
        func row(_ i: Int, nights: Int, points: Int?, qualified: Bool, perfect: Int = 0, best: Int?, splits: Int, rank: Int) -> Standing {
            Standing(
                userId: p[i].id, username: p[i].username, displayName: p[i].displayName, avatarColor: p[i].avatarColor,
                nightsCounted: nights, points: points, qualified: qualified, perfectCount: perfect, bestScore: best, rank: rank,
                avatarPath: p[i].avatarPath, splitCount: splits
            )
        }
        return [
            row(1, nights: 4, points: 354, qualified: true, perfect: 1, best: 100, splits: 6, rank: 1),
            row(0, nights: 3, points: 252, qualified: true, best: 93, splits: 5, rank: 2),
            row(2, nights: 3, points: 238, qualified: true, best: 88, splits: 3, rank: 3),
            row(3, nights: 2, points: 182, qualified: false, best: 96, splits: 2, rank: 4),
            row(4, nights: 0, points: nil, qualified: false, best: nil, splits: 0, rank: 5),
        ]
    }()
}

extension PastCompetition {
    static let samples: [PastCompetition] = [
        PastCompetition(
            competition: .endedSample,
            winners: [
                Winner(
                    userId: Profile.crewSamples[2].id, username: "noor", displayName: "Noor Bakker",
                    avatarColor: .violet, points: 431, qualified: true
                ),
            ]
        ),
    ]
}
