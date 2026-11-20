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
    /// Nil from rows written before feedback round 4: those are timed.
    var roundKind: RoundKind? = nil

    /// A timed round (week, two weeks, month), one with owner-picked dates, or a leaderboard without an end.
    nonisolated enum RoundKind: String, Codable, Sendable {
        case timed, custom, ongoing
    }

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
        case roundKind = "round_kind"
    }

    /// No end date: one long leaderboard.
    var isOngoing: Bool { roundKind == .ongoing }

    /// "Round 3", or "Ongoing" for a leaderboard without an end.
    var displayTitle: String { isOngoing ? "Ongoing" : title }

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
    /// Nights with a counted scan. Not shown since feedback round 4.
    let nightsCounted: Int
    /// The round score: every counted scan's score added up (feedback round 4). Nil without counted scans.
    let points: Int?
    /// Has a counted scan. Not ranked on.
    let qualified: Bool
    let perfectCount: Int
    let bestScore: Int?
    let rank: Int
    var avatarPath: String? = nil
    /// Counted splits in the round (scored, at a bar or not, for this crew or all crews). Shown, never ranked on.
    var splitCount: Int = 0
    /// Someone you blocked (phase 09): the server sends them as "Blocked player" without a photo.
    var isBlocked: Bool? = nil

    var id: UUID { userId }
    /// Their row can't be opened.
    var isBlockedPlayer: Bool { isBlocked == true }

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
        case isBlocked = "is_blocked"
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

    /// "6 splits" or "1 split".
    static func splits(_ count: Int) -> String {
        count == 1 ? "1 split" : "\(count.formatted()) splits"
    }

    /// The scoring rule, said the same way everywhere.
    static let pointsRule = "Every scored split adds its score to your points, at a bar or not. Points measure how well you split: one scan per pint, at most one scored split every 20 minutes."

    /// How the crew plays, for the crew info: "Rounds of 1 week, back to back", "Custom: 14 Nov – 21 Nov" or
    /// "Ongoing, no end date".
    static func rounds(_ length: RoundLength, current: Competition?) -> String {
        switch length {
        case .week, .twoWeeks, .month:
            return "Rounds of \(length.label), back to back"
        case .custom:
            guard let current, current.roundKind == .custom else { return "Custom dates" }
            return "Custom: \(customRange(current))"
        case .ongoing:
            return "Ongoing, no end date"
        }
    }

    /// "14 Nov – 21 Nov": the first and last day of a round.
    static func customRange(_ competition: Competition) -> String {
        let lastDay = competition.endsAt.addingTimeInterval(-1)
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(competition.startsAt.formatted(style)) – \(lastDay.formatted(style))"
    }

    /// "Ends in 5 days · Prize", "Starts in 2 days · Prize" or "Ongoing · Prize".
    static func roundSubtitle(_ competition: Competition, at now: Date = .now) -> String {
        if competition.isOngoing { return "Ongoing, no end date · \(competition.prizeLabel)" }
        let upcoming = competition.status(at: now) == .upcoming
        let target = upcoming ? competition.startsAt : competition.endsAt
        let left = timeLeft(until: target, from: now)
        return "\(upcoming ? "Starts in" : "Ends in") \(left) · \(competition.prizeLabel)"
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
            endsAt: .now.addingTimeInterval(length.approximateDuration), topN: 5, minNights: 1,
            createdBy: nil, createdAt: .now, roundNumber: 1,
            roundKind: length == .ongoing ? .ongoing : length == .custom ? .custom : .timed
        )
    }

    static let sample = Competition(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-0000000000C1")!,
        groupId: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000001")!,
        title: "Round 4",
        prizeText: MarketingMode.pick("Loser picks the next bar", marketing: "Loser picks the next bar"),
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
            row(1, nights: 4, points: 311, qualified: true, perfect: 1, best: 100, splits: 4, rank: 1),
            row(0, nights: 3, points: 302, qualified: true, best: 93, splits: 4, rank: 2),
            row(2, nights: 3, points: 238, qualified: true, best: 88, splits: 3, rank: 3),
            row(3, nights: 2, points: 182, qualified: true, best: 96, splits: 2, rank: 4),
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
