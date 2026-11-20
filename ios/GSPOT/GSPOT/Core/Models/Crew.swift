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
        AvatarItem(id: userId.uuidString, name: profile.displayName, color: profile.avatarColor, photoPath: profile.avatarPath)
    }
}

/// How a crew's leaderboard runs (`groups.round_length`): back-to-back rounds of a week, two weeks or a month,
/// one custom round between two dates (then ongoing), or one ongoing leaderboard without an end.
nonisolated enum RoundLength: String, Codable, CaseIterable, Hashable, Sendable {
    case week
    case twoWeeks = "two_weeks"
    case month
    case custom
    case ongoing

    var label: String {
        switch self {
        case .week: "1 week"
        case .twoWeeks: "2 weeks"
        case .month: "1 month"
        case .custom: "Custom"
        case .ongoing: "Ongoing"
        }
    }

    /// Repeats on its own: a week, two weeks or a month.
    var isRepeating: Bool {
        switch self {
        case .week, .twoWeeks, .month: true
        case .custom, .ongoing: false
        }
    }

    /// Roughly how long a round lasts, for the mock service. Ongoing never ends.
    var approximateDuration: TimeInterval {
        switch self {
        case .week: 86_400 * 7
        case .twoWeeks: 86_400 * 14
        case .month, .custom: 86_400 * 30
        case .ongoing: 86_400 * 365 * 900
        }
    }
}

/// The dates the owner picks for a custom round. The server starts it now when the start has passed.
nonisolated struct CustomRoundDates: Hashable, Sendable {
    var start: Date
    var end: Date

    /// Start of the first day to the end of the last day, in the phone's time zone.
    static func days(from first: Date, to last: Date, calendar: Calendar = .current) -> CustomRoundDates {
        let start = calendar.startOfDay(for: first)
        let lastDay = calendar.startOfDay(for: max(first, last))
        let end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay.addingTimeInterval(86_400)
        return CustomRoundDates(start: start, end: end)
    }
}

/// A row of `groups` ("crew" in the UI; `Group` would clash with SwiftUI). A crew is its own competition:
/// it plays back-to-back rounds (`competitions` rows) with the crew's prize and round length.
/// `members` and `competitions` are filled when the query embeds them; RPC results leave them empty.
nonisolated struct Crew: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let emoji: String
    /// Key in the `crew-photos` bucket; the owner sets it. Without one the page shows the emoji.
    var photoPath: String?
    let inviteCode: String
    let createdBy: UUID?
    let createdAt: Date
    /// Optional; the owner sets it. Also shown on the running round.
    var prizeText: String?
    var roundLength: RoundLength
    /// A custom round ended and the crew went ongoing: the owner is asked to set new dates or keep it going.
    var roundChoicePending: Bool
    var members: [CrewMember]
    /// Embedded with `ends_at > now`, so at most the running round.
    var competitions: [Competition]

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case emoji
        case photoPath = "photo_path"
        case inviteCode = "invite_code"
        case createdBy = "created_by"
        case createdAt = "created_at"
        case prizeText = "prize_text"
        case roundLength = "round_length"
        case roundChoicePending = "round_choice_pending"
        case members = "group_members"
        case competitions
    }

    init(
        id: UUID,
        name: String,
        emoji: String,
        photoPath: String? = nil,
        inviteCode: String,
        createdBy: UUID?,
        createdAt: Date,
        prizeText: String? = nil,
        roundLength: RoundLength = .month,
        roundChoicePending: Bool = false,
        members: [CrewMember] = [],
        competitions: [Competition] = []
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.photoPath = photoPath
        self.inviteCode = inviteCode
        self.createdBy = createdBy
        self.createdAt = createdAt
        self.prizeText = prizeText
        self.roundLength = roundLength
        self.roundChoicePending = roundChoicePending
        self.members = members
        self.competitions = competitions
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        emoji = try container.decode(String.self, forKey: .emoji)
        photoPath = try container.decodeIfPresent(String.self, forKey: .photoPath)
        inviteCode = try container.decode(String.self, forKey: .inviteCode)
        createdBy = try container.decodeIfPresent(UUID.self, forKey: .createdBy)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        prizeText = try container.decodeIfPresent(String.self, forKey: .prizeText)
        // An unknown length (a later app version's) reads as a month rather than failing the crew.
        roundLength = (try? container.decodeIfPresent(RoundLength.self, forKey: .roundLength)) ?? .month
        roundChoicePending = (try? container.decodeIfPresent(Bool.self, forKey: .roundChoicePending)) ?? false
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

    /// The running round, if the embed brought one; else the next one that hasn't started.
    func currentCompetition(at now: Date = .now) -> Competition? {
        competitions.filter { $0.endsAt > now }.min { $0.startsAt < $1.startsAt }
    }

    /// The share sheet text from SPEC 4.4 (phase 11): one https link that works with or without the app, plus the code.
    var inviteMessage: String {
        "Join my crew on Splitsy: \(inviteURL.absoluteString) (code \(inviteCode))"
    }

    /// The invite page; it opens `splitsy://join/<code>` when the app is installed.
    var inviteURL: URL { Legal.joinPage(code: inviteCode) }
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
        photoPath: "c0ffee00-0000-4000-8000-000000000001/sample.jpg",
        inviteCode: "XK7P2Q",
        createdBy: Profile.sample.id,
        createdAt: .now.addingTimeInterval(-86_400 * 30),
        prizeText: MarketingMode.pick("Loser picks the next bar", marketing: "Loser picks the next bar"),
        roundLength: .month,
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
        roundLength: .twoWeeks,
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
