import Foundation

// Feedback round 1: badges, bar crowns and duels (skill levels were dropped in feedback round 4). Badges, crowns
// and duels reward the quality of a split; the server decides every badge, crown and winner (docs/API.md).

/// A badge `profile_badges` can return.
nonisolated enum BadgeKind: String, CaseIterable, Sendable {
    case cleanSplit = "clean_split"
    case perfectSplit = "perfect_split"
    case hatTrick = "hat_trick"
    case fiveBars = "five_bars"
    case crowned

    var title: String {
        switch self {
        case .cleanSplit: "Clean split"
        case .perfectSplit: "Perfect split"
        case .hatTrick: "Hat-trick"
        case .fiveBars: "Five bars"
        case .crowned: "Crowned"
        }
    }

    /// How to earn it, shown while it's locked and on the unlock sheet.
    var detail: String {
        switch self {
        case .cleanSplit: "Score 85 or more on a split."
        case .perfectSplit: "Nail a perfect 100."
        case .hatTrick: "Three splits of 85 or more in a row."
        case .fiveBars: "A split of 65 or more at five different bars."
        case .crowned: "Hold the crown at a bar: its best split ever."
        }
    }

    var systemImage: String {
        switch self {
        case .cleanSplit: "checkmark.seal.fill"
        case .perfectSplit: "target"
        case .hatTrick: "flame.fill"
        case .fiveBars: "map.fill"
        case .crowned: "crown.fill"
        }
    }
}

/// A row of `profile_badges`.
nonisolated struct EarnedBadge: Decodable, Hashable, Sendable {
    /// Raw, so a badge added later doesn't fail the whole list on an older app.
    let badge: String
    let earnedAt: Date

    var kind: BadgeKind? { BadgeKind(rawValue: badge) }

    enum CodingKeys: String, CodingKey {
        case badge
        case earnedAt = "earned_at"
    }
}

/// A row of `my_crown_pins`: a crown held by you or a crew mate, for the map.
nonisolated struct CrownPin: Decodable, Hashable, Sendable {
    let barId: UUID
    let holderId: UUID
    let isMe: Bool
    let avatarColor: AvatarColor
    let score: Int

    enum CodingKeys: String, CodingKey {
        case barId = "bar_id"
        case holderId = "holder_id"
        case isMe = "is_me"
        case avatarColor = "avatar_color"
        case score
    }
}

/// `bar_crown`: who holds a bar's crown. The holder is only named for yourself and crew mates.
nonisolated struct BarCrown: Decodable, Hashable, Sendable {
    let score: Int
    let heldSince: Date
    let isMe: Bool
    let holderId: UUID?
    let displayName: String?
    let avatarColor: AvatarColor?

    enum CodingKeys: String, CodingKey {
        case score
        case heldSince = "held_since"
        case isMe = "is_me"
        case holderId = "holder_id"
        case displayName = "display_name"
        case avatarColor = "avatar_color"
    }
}

nonisolated enum DuelLength: String, Codable, CaseIterable, Sendable {
    case day
    case week

    var label: String {
        switch self {
        case .day: "24 hours"
        case .week: "7 days"
        }
    }
}

/// A row of `crew_duels`: one crew mate against another, best single split in the window wins.
nonisolated struct Duel: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let groupId: UUID
    let challengerId: UUID
    let opponentId: UUID
    let length: DuelLength
    let status: String
    let createdAt: Date
    let startsAt: Date?
    let endsAt: Date?
    let challengerBest: Int?
    let opponentBest: Int?
    let winnerId: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case challengerId = "challenger_id"
        case opponentId = "opponent_id"
        case length
        case status
        case createdAt = "created_at"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case challengerBest = "challenger_best"
        case opponentBest = "opponent_best"
        case winnerId = "winner_id"
    }

    enum Phase: Equatable, Sendable {
        /// Waiting for the opponent (lapses after a day).
        case pending
        case running
        case ended
        case closed
    }

    /// From the clock and the status, like rounds; the server decides the winner.
    func phase(at now: Date = .now) -> Phase {
        switch status {
        case "pending": now < createdAt.addingTimeInterval(86_400) ? .pending : .closed
        case "accepted": (endsAt.map { now < $0 } ?? false) ? .running : .ended
        default: .closed
        }
    }

    func involves(_ userId: UUID) -> Bool { challengerId == userId || opponentId == userId }
}

// MARK: Samples

extension EarnedBadge {
    static let samples: [EarnedBadge] = [
        EarnedBadge(badge: "clean_split", earnedAt: .now.addingTimeInterval(-86_400 * 12)),
        EarnedBadge(badge: "hat_trick", earnedAt: .now.addingTimeInterval(-86_400 * 3)),
        EarnedBadge(badge: "crowned", earnedAt: .now.addingTimeInterval(-86_400 * 2)),
    ]
}

extension Duel {
    static let samples: [Duel] = {
        let p = Profile.crewSamples
        return [
            Duel(
                id: UUID(), groupId: Crew.sample.id, challengerId: p[1].id, opponentId: p[0].id, length: .day,
                status: "pending", createdAt: .now.addingTimeInterval(-3_600), startsAt: nil, endsAt: nil,
                challengerBest: nil, opponentBest: nil, winnerId: nil
            ),
            Duel(
                id: UUID(), groupId: Crew.sample.id, challengerId: p[0].id, opponentId: p[2].id, length: .week,
                status: "accepted", createdAt: .now.addingTimeInterval(-86_400 * 2),
                startsAt: .now.addingTimeInterval(-86_400 * 2), endsAt: .now.addingTimeInterval(86_400 * 5),
                challengerBest: 91, opponentBest: 84, winnerId: nil
            ),
            Duel(
                id: UUID(), groupId: Crew.sample.id, challengerId: p[3].id, opponentId: p[1].id, length: .day,
                status: "accepted", createdAt: .now.addingTimeInterval(-86_400 * 4),
                startsAt: .now.addingTimeInterval(-86_400 * 4), endsAt: .now.addingTimeInterval(-86_400 * 3),
                challengerBest: 77, opponentBest: 95, winnerId: p[1].id
            ),
        ]
    }()
}

extension BadgeKind: Identifiable {
    var id: String { rawValue }
}
