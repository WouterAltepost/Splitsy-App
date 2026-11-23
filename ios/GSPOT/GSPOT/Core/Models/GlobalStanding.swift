import Foundation

/// A row of `global_leaderboard` (feedback round 7): everyone on Splitsy, ranked by the month's total points.
nonisolated struct GlobalStanding: Codable, Hashable, Identifiable, Sendable {
    let rank: Int
    let userId: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    let avatarPath: String?
    let points: Int
    let splitCount: Int
    let bestScore: Int
    let isMe: Bool

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case rank
        case userId = "user_id"
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case avatarPath = "avatar_path"
        case points
        case splitCount = "split_count"
        case bestScore = "best_score"
        case isMe = "is_me"
    }

    /// The crew leaderboard's row type, so the same podium and rows draw it.
    var standing: Standing {
        Standing(userId: userId, username: username, displayName: displayName, avatarColor: avatarColor,
                 nightsCounted: 0, points: points, qualified: true, perfectCount: 0, bestScore: bestScore,
                 rank: rank, avatarPath: avatarPath, splitCount: splitCount)
    }

    var person: PersonSummary {
        PersonSummary(id: userId, username: username, displayName: displayName, avatarColor: avatarColor, avatarPath: avatarPath)
    }
}

/// The 1st of a month in Amsterdam time, as the server counts months.
nonisolated enum LeaderboardMonth: Hashable, Sendable {
    case current, previous

    var title: String {
        switch self {
        case .current: "This month"
        case .previous: "Last month"
        }
    }

    /// Nil for this month (the server's default).
    func firstDay(now: Date = .now) -> String? {
        guard self == .previous else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let last = calendar.date(byAdding: .month, value: -1, to: thisMonth) ?? now
        let parts = calendar.dateComponents([.year, .month], from: last)
        return String(format: "%04d-%02d-01", parts.year ?? 2026, parts.month ?? 1)
    }

    /// "November", in the phone's language.
    func name(now: Date = .now) -> String {
        let date = self == .current ? now : Calendar.current.date(byAdding: .month, value: -1, to: now) ?? now
        return date.formatted(.dateTime.month(.wide))
    }
}

extension GlobalStanding {
    static let samples: [GlobalStanding] = [
        .init(rank: 1, userId: UUID(), username: "sam", displayName: "Sam de Vries", avatarColor: .teal, avatarPath: nil, points: 1_240, splitCount: 15, bestScore: 100, isMe: false),
        .init(rank: 2, userId: UUID(), username: "noor", displayName: "Noor Bakker", avatarColor: .violet, avatarPath: nil, points: 1_105, splitCount: 13, bestScore: 97, isMe: false),
        .init(rank: 3, userId: Profile.sample.id, username: Profile.sample.username, displayName: Profile.sample.displayName, avatarColor: Profile.sample.avatarColor, avatarPath: nil, points: 980, splitCount: 12, bestScore: 93, isMe: true),
        .init(rank: 4, userId: UUID(), username: "joris", displayName: "Joris Jansen", avatarColor: .moss, avatarPath: nil, points: 812, splitCount: 10, bestScore: 96, isMe: false),
        .init(rank: 5, userId: UUID(), username: "eva", displayName: "Eva Smit", avatarColor: .rose, avatarPath: nil, points: 640, splitCount: 8, bestScore: 88, isMe: false),
    ]
}
