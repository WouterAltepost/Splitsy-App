import Foundation
import Supabase

nonisolated enum ProfileServiceError: LocalizedError, Equatable {
    case usernameTaken
    /// A check constraint failed: bad username format, display name length or color.
    case invalid
    case network
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .usernameTaken: "That username is taken."
        case .invalid: "Something in your profile isn't valid. Check the fields and try again."
        case .network: "You're offline. Check your connection and try again."
        case .unknown(let message): message
        }
    }
}

/// Own profile, username availability and profile stats.
protocol ProfileService: AnyObject {
    /// True when nobody has this (normalized) username yet.
    func isUsernameAvailable(_ username: String) async throws(ProfileServiceError) -> Bool
    /// Inserts the caller's profile row. Fails with `.usernameTaken` on a race for the same name.
    func createProfile(_ profile: NewProfile) async throws(ProfileServiceError) -> Profile
    /// `nil` when the user hasn't set up a profile yet.
    func fetchProfile(id: UUID) async throws(ProfileServiceError) -> Profile?
    func updateProfile(id: UUID, _ update: ProfileUpdate) async throws(ProfileServiceError) -> Profile
    /// `profile_stats`: for yourself, or someone you share a crew with.
    func stats(userId: UUID) async throws(ProfileServiceError) -> ProfileStats
    /// `profile_badges`: earned badges, oldest first. For yourself, or someone you share a crew with.
    func badges(userId: UUID) async throws(ProfileServiceError) -> [EarnedBadge]
}

final class LiveProfileService: ProfileService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func isUsernameAvailable(_ username: String) async throws(ProfileServiceError) -> Bool {
        do {
            let rows: [IDRow] = try await client.from("profiles")
                .select("id")
                .eq("username", value: username)
                .limit(1)
                .execute()
                .value
            return rows.isEmpty
        } catch {
            throw Self.map(error)
        }
    }

    func createProfile(_ profile: NewProfile) async throws(ProfileServiceError) -> Profile {
        do {
            // Plain insert, never upsert: the column grants refuse updates to `id` and `age_confirmed_at`.
            return try await client.from("profiles")
                .insert(profile, returning: .representation)
                .select()
                .single()
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func fetchProfile(id: UUID) async throws(ProfileServiceError) -> Profile? {
        do {
            let rows: [Profile] = try await client.from("profiles")
                .select()
                .eq("id", value: id)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch {
            throw Self.map(error)
        }
    }

    func updateProfile(id: UUID, _ update: ProfileUpdate) async throws(ProfileServiceError) -> Profile {
        do {
            return try await client.from("profiles")
                .update(update, returning: .representation)
                .eq("id", value: id)
                .select()
                .single()
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func stats(userId: UUID) async throws(ProfileServiceError) -> ProfileStats {
        do {
            // `returns table` decodes as an array, even though it always has one row.
            let rows: [ProfileStats] = try await client
                .rpc("profile_stats", params: ["user_id": userId])
                .execute()
                .value
            return rows.first ?? .empty
        } catch {
            throw Self.map(error)
        }
    }

    func badges(userId: UUID) async throws(ProfileServiceError) -> [EarnedBadge] {
        do {
            return try await client.rpc("profile_badges", params: ["user_id": userId]).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct IDRow: Decodable {
        let id: UUID
        enum CodingKeys: String, CodingKey { case id }
    }

    private static func map(_ error: any Error) -> ProfileServiceError {
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.code {
            case "23505": return .usernameTaken
            case "23514": return .invalid
            default: return .unknown(postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests. Usernames in `takenUsernames` are unavailable.
final class MockProfileService: ProfileService {
    var profiles: [UUID: Profile]
    var takenUsernames: Set<String>
    var statsValue: ProfileStats
    var latency: Duration
    var failure: ProfileServiceError?

    init(
        profiles: [Profile] = [],
        takenUsernames: Set<String> = ["wouter", "sam", "guest"],
        stats: ProfileStats = .sample,
        latency: Duration = .milliseconds(400),
        failure: ProfileServiceError? = nil
    ) {
        self.profiles = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
        self.takenUsernames = takenUsernames
        self.statsValue = stats
        self.latency = latency
        self.failure = failure
    }

    func isUsernameAvailable(_ username: String) async throws(ProfileServiceError) -> Bool {
        try await simulate()
        return !takenUsernames.contains(username) && !profiles.values.contains { $0.username == username }
    }

    func createProfile(_ profile: NewProfile) async throws(ProfileServiceError) -> Profile {
        try await simulate()
        guard try await isUsernameAvailable(profile.username) else { throw .usernameTaken }
        let created = Profile(
            id: profile.id,
            username: profile.username,
            displayName: profile.displayName,
            avatarColor: profile.avatarColor,
            ageConfirmedAt: profile.ageConfirmedAt,
            createdAt: .now
        )
        profiles[created.id] = created
        return created
    }

    func fetchProfile(id: UUID) async throws(ProfileServiceError) -> Profile? {
        try await simulate()
        return profiles[id]
    }

    func updateProfile(id: UUID, _ update: ProfileUpdate) async throws(ProfileServiceError) -> Profile {
        try await simulate()
        guard var profile = profiles[id] else { throw .unknown("No profile") }
        if let username = update.username {
            guard username == profile.username || !takenUsernames.contains(username) else { throw .usernameTaken }
            profile.username = username
        }
        if let displayName = update.displayName { profile.displayName = displayName }
        if let avatarColor = update.avatarColor { profile.avatarColor = avatarColor }
        profiles[id] = profile
        return profile
    }

    func stats(userId: UUID) async throws(ProfileServiceError) -> ProfileStats {
        try await simulate()
        return statsValue
    }

    var badgesValue: [EarnedBadge] = EarnedBadge.samples

    func badges(userId: UUID) async throws(ProfileServiceError) -> [EarnedBadge] {
        try await simulate()
        return badgesValue
    }

    private func simulate() async throws(ProfileServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
