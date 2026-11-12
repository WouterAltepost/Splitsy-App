import Foundation

/// A row of `profiles`. Readable by every signed-in user, so it holds nothing private.
nonisolated struct Profile: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var username: String
    var displayName: String
    var avatarColor: AvatarColor
    /// Key in the `avatars` bucket. `nil`: initials on `avatarColor`.
    var avatarPath: String?
    let ageConfirmedAt: Date
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case avatarPath = "avatar_path"
        case ageConfirmedAt = "age_confirmed_at"
        case createdAt = "created_at"
    }

    init(
        id: UUID,
        username: String,
        displayName: String,
        avatarColor: AvatarColor,
        avatarPath: String? = nil,
        ageConfirmedAt: Date,
        createdAt: Date
    ) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarColor = avatarColor
        self.avatarPath = avatarPath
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
        avatarPath = try container.decodeIfPresent(String.self, forKey: .avatarPath)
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
    /// The average of the last 10 scored scans; only the skill level uses it. `nil` without scans.
    let recentAverage: Double?
    let scoredCount: Int
    /// Raw, so a level added later doesn't fail the stats on an older app. Nil before 3 splits.
    var skillLevelRaw: String? = nil
    /// The average over every scored split; the profile's "Average". `nil` without scans.
    var allTimeAverage: Double? = nil
    /// Distinct bars with a split at the bar.
    var barCount: Int = 0

    /// Decided by the server (`skill_level()`), from `recentAverage`.
    var skillLevel: SkillLevel? { skillLevelRaw.flatMap(SkillLevel.init(rawValue:)) }

    enum CodingKeys: String, CodingKey {
        case bestScore = "best_score"
        case perfectCount = "perfect_count"
        case recentAverage = "recent_average"
        case scoredCount = "scored_count"
        case skillLevelRaw = "skill_level"
        case allTimeAverage = "all_time_average"
        case barCount = "bar_count"
    }

    init(
        bestScore: Int?, perfectCount: Int, recentAverage: Double?, scoredCount: Int,
        skillLevelRaw: String? = nil, allTimeAverage: Double? = nil, barCount: Int = 0
    ) {
        self.bestScore = bestScore
        self.perfectCount = perfectCount
        self.recentAverage = recentAverage
        self.scoredCount = scoredCount
        self.skillLevelRaw = skillLevelRaw
        self.allTimeAverage = allTimeAverage
        self.barCount = barCount
    }

    /// Fields added later decode as absent, so a server one step behind still shows stats.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bestScore = try container.decodeIfPresent(Int.self, forKey: .bestScore)
        perfectCount = try container.decode(Int.self, forKey: .perfectCount)
        recentAverage = try container.decodeIfPresent(Double.self, forKey: .recentAverage)
        scoredCount = try container.decode(Int.self, forKey: .scoredCount)
        skillLevelRaw = try container.decodeIfPresent(String.self, forKey: .skillLevelRaw)
        allTimeAverage = try container.decodeIfPresent(Double.self, forKey: .allTimeAverage)
        barCount = try container.decodeIfPresent(Int.self, forKey: .barCount) ?? 0
    }

    static let empty = ProfileStats(bestScore: nil, perfectCount: 0, recentAverage: nil, scoredCount: 0)
    static let sample = ProfileStats(
        bestScore: 100, perfectCount: 2, recentAverage: 78.4, scoredCount: 23, skillLevelRaw: "sharp_eye",
        allTimeAverage: 71.6, barCount: 6
    )
}

extension Profile {
    static let sample = Profile(
        id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E01")!,
        username: MarketingMode.pick("wouter", marketing: "daan"),
        displayName: MarketingMode.pick("Wouter Altepost", marketing: "Daan Visser"),
        avatarColor: .clay,
        ageConfirmedAt: .now,
        createdAt: .now
    )
}
