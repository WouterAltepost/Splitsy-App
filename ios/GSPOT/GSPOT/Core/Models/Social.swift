import Foundation

/// Your follow of someone (feedback round 5): asked and waiting, accepted, or none. `.me` is your own row.
nonisolated enum FollowStatus: String, Codable, Sendable {
    case none
    case pending
    case accepted
    case me = "self"

    /// An unknown value from a newer server reads as no follow.
    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FollowStatus(rawValue: raw) ?? .none
    }
}

/// The follow side of someone's profile (`social_profile`).
nonisolated struct SocialProfile: Codable, Equatable, Sendable {
    let profileId: UUID
    var followersCount: Int
    var followingCount: Int
    /// Your follow of them.
    var followStatus: FollowStatus
    /// Their follow of you.
    var followsMe: FollowStatus
    /// You see their splits, stats and charts: yourself, a crew mate or an accepted follower.
    var canView: Bool
    /// You blocked them.
    var isBlocked: Bool
    /// On your own profile: people waiting for your answer.
    var pendingRequests: Int

    enum CodingKeys: String, CodingKey {
        case profileId = "profile_id"
        case followersCount = "followers_count"
        case followingCount = "following_count"
        case followStatus = "follow_status"
        case followsMe = "follows_me"
        case canView = "can_view"
        case isBlocked = "is_blocked"
        case pendingRequests = "pending_requests"
    }
}

/// Someone in a search result, a follow list or a request.
nonisolated struct PersonSummary: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    let avatarPath: String?
    /// Your follow of them. Requests have none (decoded as `.none`).
    var followStatus: FollowStatus
    /// Requests only: when they asked.
    let requestedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case avatarPath = "avatar_path"
        case followStatus = "follow_status"
        case requestedAt = "requested_at"
    }

    init(id: UUID, username: String, displayName: String, avatarColor: AvatarColor, avatarPath: String? = nil,
         followStatus: FollowStatus = .none, requestedAt: Date? = nil) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarColor = avatarColor
        self.avatarPath = avatarPath
        self.followStatus = followStatus
        self.requestedAt = requestedAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        username = try container.decode(String.self, forKey: .username)
        displayName = try container.decode(String.self, forKey: .displayName)
        avatarColor = AvatarColor(rawValue: try container.decode(String.self, forKey: .avatarColor).uppercased()) ?? .taupe
        avatarPath = try container.decodeIfPresent(String.self, forKey: .avatarPath)
        followStatus = try container.decodeIfPresent(FollowStatus.self, forKey: .followStatus) ?? .none
        requestedAt = try container.decodeIfPresent(Date.self, forKey: .requestedAt)
    }

    init(_ profile: Profile, followStatus: FollowStatus = .none) {
        self.init(id: profile.id, username: profile.username, displayName: profile.displayName,
                  avatarColor: profile.avatarColor, avatarPath: profile.avatarPath, followStatus: followStatus)
    }
}

/// Why someone is reported. Matches `user_reports.reason`.
nonisolated enum UserReportReason: String, CaseIterable, Identifiable, Sendable {
    case spam
    case offensive
    case impersonation
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spam: "Spam or ads"
        case .offensive: "Offensive name or photo"
        case .impersonation: "Pretending to be someone"
        case .other: "Something else"
        }
    }
}

enum FollowList: String, Hashable, Sendable {
    case followers
    case following

    var title: String {
        switch self {
        case .followers: "Followers"
        case .following: "Following"
        }
    }
}

extension SocialProfile {
    static let sample = SocialProfile(
        profileId: Profile.sample.id, followersCount: 12, followingCount: 9, followStatus: .me, followsMe: .me,
        canView: true, isBlocked: false, pendingRequests: 2
    )
}

extension PersonSummary {
    static let samples: [PersonSummary] = [
        PersonSummary(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E02")!, username: "sam", displayName: "Sam de Vries", avatarColor: .teal, followStatus: .accepted),
        PersonSummary(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E03")!, username: "noor", displayName: "Noor Bakker", avatarColor: .violet, followStatus: .pending),
        PersonSummary(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E21")!, username: "finn_o", displayName: "Finn O'Brien", avatarColor: .gold),
        PersonSummary(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E22")!, username: "lotte", displayName: "Lotte Jansen", avatarColor: .rose),
    ]

    static let requestSamples: [PersonSummary] = [
        PersonSummary(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E23")!, username: "mila", displayName: "Mila Visser", avatarColor: .teal, requestedAt: .now.addingTimeInterval(-3_600 * 3)),
        PersonSummary(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E24")!, username: "daan", displayName: "Daan Smit", avatarColor: .gold, requestedAt: .now.addingTimeInterval(-86_400 * 2)),
    ]
}
