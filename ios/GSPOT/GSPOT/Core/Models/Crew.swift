import Foundation

nonisolated enum CrewRole: String, Codable, Sendable {
    case owner, member
}

/// A row of `group_members` with the member's profile embedded (`profiles(*)`).
nonisolated struct CrewMember: Codable, Hashable, Identifiable, Sendable {
    let userId: UUID
    let role: CrewRole
    let joinedAt: Date
    let profile: Profile

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case role
        case joinedAt = "joined_at"
        case profile = "profiles"
    }

    var avatarItem: AvatarItem {
        AvatarItem(id: userId.uuidString, name: profile.displayName, color: profile.avatarColor)
    }
}

/// A row of `groups` ("crew" in the UI; `Group` would clash with SwiftUI).
/// `members` and `competitions` are filled when the query embeds them; RPC results leave them empty.
nonisolated struct Crew: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let emoji: String
    let inviteCode: String
    let createdBy: UUID?
    let createdAt: Date
    var members: [CrewMember]
    /// Embedded with `ends_at > now`, so at most the one active or upcoming competition.
    var competitions: [Competition]

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case emoji
        case inviteCode = "invite_code"
        case createdBy = "created_by"
        case createdAt = "created_at"
        case members = "group_members"
        case competitions
    }

    init(
        id: UUID,
        name: String,
        emoji: String,
        inviteCode: String,
        createdBy: UUID?,
        createdAt: Date,
        members: [CrewMember] = [],
        competitions: [Competition] = []
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.inviteCode = inviteCode
        self.createdBy = createdBy
        self.createdAt = createdAt
        self.members = members
        self.competitions = competitions
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        emoji = try container.decode(String.self, forKey: .emoji)
        inviteCode = try container.decode(String.self, forKey: .inviteCode)
        createdBy = try container.decodeIfPresent(UUID.self, forKey: .createdBy)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        members = try container.decodeIfPresent([CrewMember].self, forKey: .members) ?? []
        competitions = try container.decodeIfPresent([Competition].self, forKey: .competitions) ?? []
    }

    /// Owner first, then by who joined first.
    var sortedMembers: [CrewMember] {
        members.sorted { lhs, rhs in
            if lhs.role != rhs.role { return lhs.role == .owner }
            return lhs.joinedAt < rhs.joinedAt
        }
    }

    var memberIds: [UUID] { members.map(\.userId) }

    func isOwner(_ userId: UUID) -> Bool {
        members.contains { $0.userId == userId && $0.role == .owner }
    }

    func member(_ userId: UUID) -> CrewMember? {
        members.first { $0.userId == userId }
    }

    /// The active or upcoming competition, if the embed brought one.
    func currentCompetition(at now: Date = .now) -> Competition? {
        competitions.filter { $0.endsAt > now }.min { $0.startsAt < $1.startsAt }
    }

    /// The share sheet text from SPEC 4.4: the code plus the `splitsy://` link.
    var inviteMessage: String {
        "Join my crew on Splitsy: code \(inviteCode)\n\(inviteURL.absoluteString)"
    }

    var inviteURL: URL { URL(string: "splitsy://join/\(inviteCode)")! }
}

/// `group_preview_by_code`: what the join sheet shows before the user is a member.
nonisolated struct CrewPreview: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let emoji: String
    let memberCount: Int
    let isMember: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case emoji
        case memberCount = "member_count"
        case isMember = "is_member"
    }
}

nonisolated extension Crew {
    /// The member limit enforced by `join_group_by_code`.
    static let maxMembers = 20

    /// The emoji picker's curated grid.
    static let emojiChoices = [
        "🍺", "🍻", "🎳", "🎯", "🏆", "👑", "🔥", "⚡️",
        "🌙", "⭐️", "🎲", "🎸", "🦊", "🐺", "🦉", "🐙",
        "🍀", "🌊", "⛰️", "🚲", "⚓️", "🎩", "🧢", "🪩",
    ]
}

extension Profile {
    /// Crew mates for previews and mock services.
    static let crewSamples: [Profile] = [
        .sample,
        Profile(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E02")!, username: "sam", displayName: "Sam de Vries", avatarColor: .teal, ageConfirmedAt: .now, createdAt: .now),
        Profile(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E03")!, username: "noor", displayName: "Noor Bakker", avatarColor: .violet, ageConfirmedAt: .now, createdAt: .now),
        Profile(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E04")!, username: "joris", displayName: "Joris Jansen", avatarColor: .moss, ageConfirmedAt: .now, createdAt: .now),
        Profile(id: UUID(uuidString: "6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E05")!, username: "eva", displayName: "Eva Smit", avatarColor: .rose, ageConfirmedAt: .now, createdAt: .now),
    ]
}

extension Crew {
    static let sample = Crew(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000001")!,
        name: "Thursday Club",
        emoji: "🍺",
        inviteCode: "XK7P2Q",
        createdBy: Profile.sample.id,
        createdAt: .now.addingTimeInterval(-86_400 * 30),
        members: Profile.crewSamples.enumerated().map { index, profile in
            CrewMember(
                userId: profile.id,
                role: index == 0 ? .owner : .member,
                joinedAt: .now.addingTimeInterval(-86_400 * Double(30 - index)),
                profile: profile
            )
        },
        competitions: [.sample]
    )

    static let quietSample = Crew(
        id: UUID(uuidString: "C0FFEE00-0000-4000-8000-000000000002")!,
        name: "Office Pints",
        emoji: "🎯",
        inviteCode: "M4RT9W",
        createdBy: Profile.crewSamples[1].id,
        createdAt: .now.addingTimeInterval(-86_400 * 10),
        members: Profile.crewSamples.prefix(3).enumerated().map { index, profile in
            CrewMember(
                userId: profile.id,
                role: index == 1 ? .owner : .member,
                joinedAt: .now.addingTimeInterval(-86_400 * Double(10 - index)),
                profile: profile
            )
        }
    )

    static let samples: [Crew] = [.sample, .quietSample]
}
