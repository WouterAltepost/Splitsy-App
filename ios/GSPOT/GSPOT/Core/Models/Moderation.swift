import Foundation

/// What can be reported (phase 09). `profile` is a report about a person (`report_user`); the rest go through
/// `report_content`.
nonisolated enum ReportKind: String, Codable, Hashable, Sendable {
    case profile, scan, avatar, crew, plan

    /// "Report this …" in menus and the report sheet's title.
    var noun: String {
        switch self {
        case .profile: "person"
        case .scan: "split"
        case .avatar: "profile photo"
        case .crew: "crew"
        case .plan: "plan"
        }
    }

    /// What happens for the reporter right after reporting.
    var hiddenNote: String {
        switch self {
        case .profile: "A founder will look at it within 24 hours. You can also block them."
        case .scan: "The split is hidden for you, and a founder will look at it within 24 hours."
        case .avatar: "The photo is hidden for you, and a founder will look at it within 24 hours."
        case .crew: "The crew photo is hidden for you, and a founder will look at it within 24 hours. You can leave the crew any time."
        case .plan: "The plan is hidden for you, and a founder will look at it within 24 hours."
        }
    }
}

/// Something the user reported and no longer sees (`content_hides`).
nonisolated struct ContentHide: Decodable, Hashable, Sendable {
    let kind: ReportKind
    let targetId: UUID
    /// For avatars and crews: the photo that was reported.
    let photoPath: String?

    enum CodingKeys: String, CodingKey {
        case kind
        case targetId = "target_id"
        case photoPath = "photo_path"
    }
}

/// A message from the founders, shown once (`user_notices`).
nonisolated struct UserNotice: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let kind: String
    let message: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case message
        case createdAt = "created_at"
    }

    var title: String { kind == "removed" ? "Something you posted was removed" : "A message from Splitsy" }

    static let sample = UserNotice(
        id: UUID(), kind: "warning",
        message: "A founder looked at a report about your account. Keep it friendly: repeated reports can get your account suspended.",
        createdAt: .now
    )
}

/// Someone you blocked (`my_blocks`).
nonisolated struct BlockedPerson: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    let avatarPath: String?
    let blockedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case avatarPath = "avatar_path"
        case blockedAt = "blocked_at"
    }

    init(id: UUID, username: String, displayName: String, avatarColor: AvatarColor, avatarPath: String?, blockedAt: Date) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarColor = avatarColor
        self.avatarPath = avatarPath
        self.blockedAt = blockedAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        username = try container.decode(String.self, forKey: .username)
        displayName = try container.decode(String.self, forKey: .displayName)
        avatarColor = AvatarColor(rawValue: try container.decode(String.self, forKey: .avatarColor).uppercased()) ?? .taupe
        avatarPath = try container.decodeIfPresent(String.self, forKey: .avatarPath)
        blockedAt = try container.decode(Date.self, forKey: .blockedAt)
    }

    static let samples = [
        BlockedPerson(id: UUID(), username: "loud_larry", displayName: "Larry", avatarColor: .indigo, avatarPath: nil,
                      blockedAt: .now.addingTimeInterval(-86_400 * 3)),
    ]
}

/// What a founder decides about a report (`moderate`).
nonisolated enum ModerationDecision: String, Sendable {
    case dismiss, remove, warn, ban
}

/// One open report in the founders' queue (`moderate` action `list`).
nonisolated struct ModerationReport: Decodable, Hashable, Identifiable, Sendable {
    /// `user` (a person) or `content`.
    let reportType: String
    let id: UUID
    let kind: ReportKind
    let targetId: UUID
    let reason: String
    let note: String?
    let createdAt: Date
    let reporter: Person?
    let owner: Person?
    let snapshot: Snapshot
    let reportsAboutOwner: Int
    /// A short-lived link to the reported photo.
    let photoURL: URL?

    enum CodingKeys: String, CodingKey {
        case reportType = "report_type"
        case id
        case kind
        case targetId = "target_id"
        case reason
        case note
        case createdAt = "created_at"
        case reporter
        case owner
        case snapshot
        case reportsAboutOwner = "reports_about_owner"
        case photoURL = "photo_url"
    }

    nonisolated struct Person: Decodable, Hashable, Sendable {
        let id: UUID
        let username: String
        let displayName: String
        let bannedAt: Date?

        enum CodingKeys: String, CodingKey {
            case id
            case username
            case displayName = "display_name"
            case bannedAt = "banned_at"
        }
    }

    /// What was reported, as it was then.
    nonisolated struct Snapshot: Decodable, Hashable, Sendable {
        var name: String?
        var emoji: String?
        var prizeText: String?
        var title: String?
        var note: String?
        var locationText: String?
        var displayName: String?
        var username: String?
        var score: Int?

        enum CodingKeys: String, CodingKey {
            case name
            case emoji
            case prizeText = "prize_text"
            case title
            case note
            case locationText = "location_text"
            case displayName = "display_name"
            case username
            case score
        }
    }

    var reasonTitle: String { UserReportReason(rawValue: reason)?.title ?? reason }

    /// The reported words, if any, one per line.
    var reportedText: [String] {
        [
            snapshot.emoji.map { e in snapshot.name.map { "\(e) \($0)" } ?? e } ?? snapshot.name,
            snapshot.prizeText.map { "Prize: \($0)" },
            snapshot.title.map { "Title: \($0)" },
            snapshot.locationText.map { "Place: \($0)" },
            snapshot.note.map { "Note: \($0)" },
            kind == .profile ? snapshot.displayName.map { "\($0) (@\(snapshot.username ?? ""))" } : nil,
        ].compactMap { $0 }
    }

    static let samples: [ModerationReport] = [
        ModerationReport(
            reportType: "content", id: UUID(), kind: .scan, targetId: UUID(), reason: "offensive", note: "Not a pint",
            createdAt: .now.addingTimeInterval(-3_600),
            reporter: Person(id: UUID(), username: "sam", displayName: "Sam de Vries", bannedAt: nil),
            owner: Person(id: UUID(), username: "loud_larry", displayName: "Larry", bannedAt: nil),
            snapshot: Snapshot(score: 42), reportsAboutOwner: 2, photoURL: nil
        ),
        ModerationReport(
            reportType: "content", id: UUID(), kind: .crew, targetId: UUID(), reason: "offensive", note: nil,
            createdAt: .now.addingTimeInterval(-7_200),
            reporter: Person(id: UUID(), username: "noor", displayName: "Noor", bannedAt: nil),
            owner: Person(id: UUID(), username: "loud_larry", displayName: "Larry", bannedAt: nil),
            snapshot: Snapshot(name: "Rude crew name", emoji: "🍺", prizeText: "Loser buys dinner"),
            reportsAboutOwner: 2, photoURL: nil
        ),
        ModerationReport(
            reportType: "user", id: UUID(), kind: .profile, targetId: UUID(), reason: "impersonation", note: "Uses my name",
            createdAt: .now.addingTimeInterval(-86_400),
            reporter: Person(id: UUID(), username: "daan", displayName: "Daan Visser", bannedAt: nil),
            owner: Person(id: UUID(), username: "daan_v", displayName: "Daan Visser", bannedAt: nil),
            snapshot: Snapshot(displayName: "Daan Visser", username: "daan_v"), reportsAboutOwner: 1, photoURL: nil
        ),
    ]
}

nonisolated extension Profile {
    /// How someone you blocked shows in a shared crew: no name, no photo.
    func anonymisedAsBlocked() -> Profile {
        var copy = self
        copy.displayName = "Blocked player"
        copy.username = ""
        copy.avatarPath = nil
        copy.avatarColor = .taupe
        return copy
    }
}

/// Server errors from phase 09 that any write can hit, in friendly words.
nonisolated enum ModerationCopy {
    /// The word filter (`inappropriate_text`) on names, crew names, prizes and plan text.
    static let inappropriateText = "Let's keep it friendly. Try other words."
    static let suspended = "This account is suspended for breaking the Splitsy terms of use."

    /// The copy for a server message, if it's one of these.
    static func message(for serverMessage: String) -> String? {
        switch serverMessage {
        case "inappropriate_text": inappropriateText
        case "account_suspended": suspended
        default: nil
        }
    }
}
