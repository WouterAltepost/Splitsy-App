import Foundation

/// A row of `competitions`. There's no status column: it follows from the clock (API.md).
nonisolated struct Competition: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let groupId: UUID
    var title: String
    var prizeText: String
    var startsAt: Date
    var endsAt: Date
    var topN: Int
    var minNights: Int
    let createdBy: UUID?
    let createdAt: Date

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
    }

    enum Status: Equatable, Sendable {
        case upcoming, active, ended
    }

    func status(at now: Date = .now) -> Status {
        if now < startsAt { return .upcoming }
        return now < endsAt ? .active : .ended
    }

    /// Only the creator can edit, and only before the start (RLS enforces the same).
    func isEditable(by userId: UUID, at now: Date = .now) -> Bool {
        createdBy == userId && status(at: now) == .upcoming
    }
}

/// One row of `competition_standings`.
nonisolated struct Standing: Codable, Hashable, Identifiable, Sendable {
    let userId: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    /// Capped at `top_n` by the server.
    let nightsCounted: Int
    let average: Double?
    let qualified: Bool
    let perfectCount: Int
    let bestScore: Int?
    let rank: Int

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case nightsCounted = "nights_counted"
        case average
        case qualified
        case perfectCount = "perfect_count"
        case bestScore = "best_score"
        case rank
    }

    /// Someone with at least one counted night; only they go on the podium.
    var hasScored: Bool { average != nil }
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
        let average: Double?
        let qualified: Bool

        var id: UUID { userId }

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case username
            case displayName = "display_name"
            case avatarColor = "avatar_color"
            case average
            case qualified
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

/// `create_competition` parameters. `starts_at` null means "now" on the server.
nonisolated struct NewCompetition: Encodable, Hashable, Sendable {
    let groupId: UUID
    let title: String
    let prizeText: String
    let startsAt: Date?
    let endsAt: Date
    let topN: Int
    let minNights: Int

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case title
        case prizeText = "prize_text"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case topN = "top_n"
        case minNights = "min_nights"
    }
}

/// The columns the creator may change before the start.
nonisolated struct CompetitionUpdate: Encodable, Hashable, Sendable {
    let title: String
    let prizeText: String
    let startsAt: Date
    let endsAt: Date
    let topN: Int
    let minNights: Int

    enum CodingKeys: String, CodingKey {
        case title
        case prizeText = "prize_text"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case topN = "top_n"
        case minNights = "min_nights"
    }
}

/// Display helpers shared by the leaderboard, cards and the celebration.
nonisolated enum CompetitionCopy {
    /// "84.5", or "–" without counted nights.
    static func average(_ value: Double?) -> String {
        guard let value else { return "–" }
        return value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// "2/3 nights" for someone not qualified yet, "3 nights" once they are.
    static func nights(_ standing: Standing, minNights: Int) -> String {
        if standing.qualified {
            return standing.nightsCounted == 1 ? "1 night" : "\(standing.nightsCounted) nights"
        }
        return "\(standing.nightsCounted)/\(minNights) nights"
    }

    /// "Sam won", "Sam and Noor share the win", or "You won!".
    static func winnerHeadline(_ winners: [PastCompetition.Winner], me: UUID) -> String {
        if winners.count == 1, winners[0].userId == me { return "You won!" }
        if winners.count > 1, winners.contains(where: { $0.userId == me }) { return "You share the win!" }
        let names = winners.map { firstName($0.displayName) }.formatted(.list(type: .and))
        return winners.count == 1 ? "\(names) won" : "\(names) share the win"
    }

    static func firstName(_ displayName: String) -> String {
        displayName.split(separator: " ").first.map(String.init) ?? displayName
    }
}

extension Competition {
    static let sample = Competition(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-0000000000C1")!,
        groupId: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000001")!,
        title: "October Split-off",
        prizeText: "Loser buys the first round",
        startsAt: .now.addingTimeInterval(-86_400 * 6),
        endsAt: .now.addingTimeInterval(86_400 * 2 + 3_600 * 4),
        topN: 5,
        minNights: 3,
        createdBy: Profile.sample.id,
        createdAt: .now.addingTimeInterval(-86_400 * 6)
    )

    static let endedSample = Competition(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-0000000000C2")!,
        groupId: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000001")!,
        title: "September Showdown",
        prizeText: "Winner picks the next bar",
        startsAt: .now.addingTimeInterval(-86_400 * 40),
        endsAt: .now.addingTimeInterval(-86_400 * 10),
        topN: 5,
        minNights: 3,
        createdBy: Profile.crewSamples[1].id,
        createdAt: .now.addingTimeInterval(-86_400 * 40)
    )
}

extension Standing {
    static let samples: [Standing] = {
        let p = Profile.crewSamples
        func row(_ i: Int, nights: Int, average: Double?, qualified: Bool, perfect: Int = 0, best: Int?, rank: Int) -> Standing {
            Standing(
                userId: p[i].id, username: p[i].username, displayName: p[i].displayName, avatarColor: p[i].avatarColor,
                nightsCounted: nights, average: average, qualified: qualified, perfectCount: perfect, bestScore: best, rank: rank
            )
        }
        return [
            row(1, nights: 4, average: 88.5, qualified: true, perfect: 1, best: 100, rank: 1),
            row(0, nights: 3, average: 84, qualified: true, best: 93, rank: 2),
            row(2, nights: 3, average: 79.3, qualified: true, best: 88, rank: 3),
            row(3, nights: 2, average: 91, qualified: false, best: 96, rank: 4),
            row(4, nights: 0, average: nil, qualified: false, best: nil, rank: 5),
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
                    avatarColor: .violet, average: 86.2, qualified: true
                ),
            ]
        ),
    ]
}
