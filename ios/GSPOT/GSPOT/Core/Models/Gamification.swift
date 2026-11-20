import Foundation

// Feedback round 1: badges and bar crowns (skill levels were dropped in feedback round 4, duels archived on
// 20 Nov 2026). They reward the quality of a split; the server decides every badge, crown and winner (docs/API.md).

/// A badge `profile_badges` can return.
nonisolated enum BadgeKind: String, CaseIterable, Sendable {
    case cleanSplit = "clean_split"
    case perfectSplit = "perfect_split"
    case hatTrick = "hat_trick"
    case fiveBars = "five_bars"
    case crowned
    // Feedback round 6: where and when you split, and how well, never how many pints.
    case abroad
    case stPatricks = "st_patricks"
    case sundaySession = "sunday_session"
    case explorer
    case clean25 = "clean_25"
    case clean50 = "clean_50"
    case clean100 = "clean_100"
    case roundWinner = "round_winner"
    case dynasty
    // Map tips: suggested bars and reports that were confirmed.
    case scout
    case pathfinder
    case cartographer

    var title: String {
        switch self {
        case .cleanSplit: "Clean split"
        case .perfectSplit: "Perfect split"
        case .hatTrick: "Hat-trick"
        case .fiveBars: "Five bars"
        case .crowned: "Crowned"
        case .abroad: "Abroad"
        case .stPatricks: "St. Patrick's"
        case .sundaySession: "Sunday Session"
        case .explorer: "Explorer"
        case .clean25: "Clean 25"
        case .clean50: "Clean 50"
        case .clean100: "Clean 100"
        case .roundWinner: "Round Winner"
        case .dynasty: "Dynasty"
        case .scout: "Scout"
        case .pathfinder: "Pathfinder"
        case .cartographer: "Cartographer"
        }
    }

    /// How to earn it, shown while it's locked and on the unlock sheet.
    var detail: String {
        switch self {
        case .cleanSplit: "Score 85 or more on a split."
        case .perfectSplit: "Nail a perfect 100."
        case .hatTrick: "Three splits of 85 or more in a row."
        case .fiveBars: "A split of 65 or more at five different bars."
        case .crowned: "Hold the crown at a bar: the best split there in one of your crews."
        case .abroad: "Split a G at a bar in a second country."
        case .stPatricks: "Split a G on St. Patrick's Day, 17 March."
        case .sundaySession: "Split a G on a Sunday."
        case .explorer: "Split a G at ten different bars."
        case .clean25: "25 splits of 85 or more."
        case .clean50: "50 splits of 85 or more."
        case .clean100: "100 splits of 85 or more."
        case .roundWinner: "Win a crew round."
        case .dynasty: "Win three crew rounds."
        case .scout: "A bar you suggested or reported checks out."
        case .pathfinder: "Five of your bar tips check out."
        case .cartographer: "Ten of your bar tips check out."
        }
    }

    var systemImage: String {
        switch self {
        case .cleanSplit: "checkmark.seal.fill"
        case .perfectSplit: "target"
        case .hatTrick: "flame.fill"
        case .fiveBars: "map.fill"
        case .crowned: "crown.fill"
        case .abroad: "airplane"
        case .stPatricks: "leaf.fill"
        case .sundaySession: "sun.max.fill"
        case .explorer: "map.circle.fill"
        case .clean25: "25.circle.fill"
        case .clean50: "50.circle.fill"
        case .clean100: "rosette"
        case .roundWinner: "trophy.fill"
        case .dynasty: "trophy.circle.fill"
        case .scout: "binoculars.fill"
        case .pathfinder: "signpost.right.fill"
        case .cartographer: "globe.europe.africa.fill"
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

/// `bar_crown`: who holds a bar's crown within your crews: you or a crew mate (since 15 Nov 2026, always named).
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

// MARK: Samples

extension EarnedBadge {
    static let samples: [EarnedBadge] = [
        EarnedBadge(badge: "clean_split", earnedAt: .now.addingTimeInterval(-86_400 * 12)),
        EarnedBadge(badge: "hat_trick", earnedAt: .now.addingTimeInterval(-86_400 * 3)),
        EarnedBadge(badge: "crowned", earnedAt: .now.addingTimeInterval(-86_400 * 2)),
    ]
}

extension BadgeKind: Identifiable {
    var id: String { rawValue }
}
