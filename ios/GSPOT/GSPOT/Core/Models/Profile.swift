import Foundation

/// A row of `profiles`. Readable by every signed-in user, so it holds nothing private.
nonisolated struct Profile: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var username: String
    var displayName: String
    var avatarColor: AvatarColor
    let ageConfirmedAt: Date
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case ageConfirmedAt = "age_confirmed_at"
        case createdAt = "created_at"
    }

    init(
        id: UUID,
        username: String,
        displayName: String,
        avatarColor: AvatarColor,
        ageConfirmedAt: Date,
        createdAt: Date
    ) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarColor = avatarColor
        self.ageConfirmedAt = ageConfirmedAt
        self.createdAt = createdAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        username = try container.decode(String.self, forKey: .username)
        displayName = try container.decode(String.self, forKey: .displayName)
        // A color outside the presets (say, a palette change later) shouldn't make the whole row unreadable.
        let rawColor = try container.decode(String.self, forKey: .avatarColor)
        avatarColor = AvatarColor(rawValue: rawColor.uppercased()) ?? .taupe
        ageConfirmedAt = try container.decode(Date.self, forKey: .ageConfirmedAt)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }
}

/// The insert payload for a new profile. Never contains a date of birth.
nonisolated struct NewProfile: Encodable, Sendable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    let ageConfirmedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case ageConfirmedAt = "age_confirmed_at"
    }
}

/// The columns a user may change on their own profile. `nil` fields are left out of the update.
nonisolated struct ProfileUpdate: Encodable, Sendable {
    var username: String?
    var displayName: String?
    var avatarColor: AvatarColor?

    enum CodingKeys: String, CodingKey {
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
    }

    var isEmpty: Bool { username == nil && displayName == nil && avatarColor == nil }
}

/// One row of `profile_stats`: every scored scan, at a bar or not. Never counts pints beyond "splits scored".
nonisolated struct ProfileStats: Decodable, Equatable, Sendable {
    /// `nil` without scans.
    let bestScore: Int?
    let perfectCount: Int
    /// The average of the last 10 scored scans. `nil` without scans.
    let recentAverage: Double?
    let scoredCount: Int
    /// Raw, so a level added later doesn't fail the stats on an older app. Nil before 3 splits.
    var skillLevelRaw: String? = nil

    /// Decided by the server (`skill_level()`), from `recentAverage`.
    var skillLevel: SkillLevel? { skillLevelRaw.flatMap(SkillLevel.init(rawValue:)) }

    enum CodingKeys: String, CodingKey {
        case bestScore = "best_score"
        case perfectCount = "perfect_count"
        case recentAverage = "recent_average"
        case scoredCount = "scored_count"
        case skillLevelRaw = "skill_level"
    }

    static let empty = ProfileStats(bestScore: nil, perfectCount: 0, recentAverage: nil, scoredCount: 0)
    static let sample = ProfileStats(bestScore: 100, perfectCount: 2, recentAverage: 78.4, scoredCount: 23, skillLevelRaw: "sharp_eye")
}

extension Profile {
    static let sample = Profile(
        id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E01")!,
        username: "wouter",
        displayName: "Wouter Altepost",
        avatarColor: .clay,
        ageConfirmedAt: .now,
        createdAt: .now
    )
}
