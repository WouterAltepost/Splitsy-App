import Foundation
import Supabase

nonisolated enum SocialServiceError: LocalizedError, Equatable {
    case network
    /// Not found, or blocked either way (the server doesn't say which).
    case notFound
    /// Their profile is only for followers (`not_allowed`).
    case notAllowed
    case rateLimited
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .notFound: "This person isn't on Splitsy anymore."
        case .notAllowed: "Only their followers can see this."
        case .rateLimited: "That's a lot for one day. Try again tomorrow."
        case .unknown(let message): message
        }
    }
}

/// Following people (feedback round 5): requests, search, lists, blocking and reporting.
protocol SocialService: AnyObject {
    /// `social_profile`: counts, both follows, whether you see their splits, your open requests.
    func profile(userId: UUID) async throws(SocialServiceError) -> SocialProfile
    /// Any profile, for opening someone from a list.
    func person(userId: UUID) async throws(SocialServiceError) -> PersonSummary
    /// By username or name; at least 2 characters.
    func search(_ query: String) async throws(SocialServiceError) -> [PersonSummary]
    /// Asks to follow. Returns `.pending` until they accept.
    func follow(userId: UUID) async throws(SocialServiceError) -> FollowStatus
    /// Unfollows, or takes back a request.
    func unfollow(userId: UUID) async throws(SocialServiceError)
    func requests() async throws(SocialServiceError) -> [PersonSummary]
    func respond(to followerId: UUID, accept: Bool) async throws(SocialServiceError)
    func removeFollower(_ followerId: UUID) async throws(SocialServiceError)
    func list(_ list: FollowList, of userId: UUID) async throws(SocialServiceError) -> [PersonSummary]
    func block(userId: UUID) async throws(SocialServiceError)
    func unblock(userId: UUID) async throws(SocialServiceError)
    func report(userId: UUID, reason: UserReportReason, note: String?) async throws(SocialServiceError)
}

final class LiveSocialService: SocialService {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func profile(userId: UUID) async throws(SocialServiceError) -> SocialProfile {
        do {
            let rows: [SocialProfile] = try await client.rpc("social_profile", params: ["user_id": userId]).execute().value
            guard let row = rows.first else { throw SocialServiceError.notFound }
            return row
        } catch {
            throw Self.map(error)
        }
    }

    func person(userId: UUID) async throws(SocialServiceError) -> PersonSummary {
        do {
            let rows: [PersonSummary] = try await client.from("profiles")
                .select("id, username, display_name, avatar_color, avatar_path")
                .eq("id", value: userId)
                .limit(1)
                .execute()
                .value
            guard let row = rows.first else { throw SocialServiceError.notFound }
            return row
        } catch {
            throw Self.map(error)
        }
    }

    func search(_ query: String) async throws(SocialServiceError) -> [PersonSummary] {
        do {
            return try await client.rpc("search_profiles", params: ["query": query]).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func follow(userId: UUID) async throws(SocialServiceError) -> FollowStatus {
        do {
            let status: String = try await client.rpc("follow_user", params: ["target": userId]).execute().value
            return FollowStatus(rawValue: status) ?? .pending
        } catch {
            throw Self.map(error)
        }
    }

    func unfollow(userId: UUID) async throws(SocialServiceError) {
        do {
            try await client.rpc("unfollow_user", params: ["target": userId]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func requests() async throws(SocialServiceError) -> [PersonSummary] {
        do {
            return try await client.rpc("follow_requests").execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func respond(to followerId: UUID, accept: Bool) async throws(SocialServiceError) {
        do {
            try await client.rpc("respond_follow_request", params: RespondParams(follower: followerId, accept: accept)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func removeFollower(_ followerId: UUID) async throws(SocialServiceError) {
        do {
            try await client.rpc("remove_follower", params: ["follower": followerId]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func list(_ list: FollowList, of userId: UUID) async throws(SocialServiceError) -> [PersonSummary] {
        do {
            return try await client.rpc("follow_list", params: ListParams(userId: userId, kind: list.rawValue)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func block(userId: UUID) async throws(SocialServiceError) {
        do {
            try await client.rpc("block_user", params: ["target": userId]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func unblock(userId: UUID) async throws(SocialServiceError) {
        do {
            try await client.rpc("unblock_user", params: ["target": userId]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func report(userId: UUID, reason: UserReportReason, note: String?) async throws(SocialServiceError) {
        do {
            try await client.rpc("report_user", params: ReportParams(target: userId, reason: reason.rawValue, note: note)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct RespondParams: Encodable, Sendable {
        let follower: UUID
        let accept: Bool
        enum CodingKeys: String, CodingKey { case follower, accept }
    }

    private nonisolated struct ListParams: Encodable, Sendable {
        let userId: UUID
        let kind: String
        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case kind
        }
    }

    private nonisolated struct ReportParams: Encodable, Sendable {
        let target: UUID
        let reason: String
        let note: String?
        enum CodingKeys: String, CodingKey { case target, reason, note }
    }

    private static func map(_ error: any Error) -> SocialServiceError {
        if let mapped = error as? SocialServiceError { return mapped }
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.message {
            case "not_found", "cannot_follow_self": return .notFound
            case "not_allowed": return .notAllowed
            case "rate_limited": return .rateLimited
            default: return .unknown(postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

/// For previews and tests. The signed-in mock user is `Profile.sample`; follows to people whose username starts
/// with "auto" are accepted straight away, others wait.
final class MockSocialService: SocialService {
    var people: [PersonSummary]
    var requestList: [PersonSummary]
    var followers: [PersonSummary]
    /// Your follows, by person.
    var following: [UUID: FollowStatus]
    var blocked: Set<UUID> = []
    var reports: [(UUID, UserReportReason)] = []
    var latency: Duration
    var failure: SocialServiceError?

    init(
        people: [PersonSummary] = PersonSummary.samples,
        requests: [PersonSummary] = PersonSummary.requestSamples,
        followers: [PersonSummary] = Array(PersonSummary.samples.prefix(2)),
        following: [UUID: FollowStatus] = [PersonSummary.samples[0].id: .accepted, PersonSummary.samples[1].id: .pending],
        latency: Duration = .milliseconds(350),
        failure: SocialServiceError? = nil
    ) {
        self.people = people
        self.requestList = requests
        self.followers = followers
        self.following = following
        self.latency = latency
        self.failure = failure
    }

    func profile(userId: UUID) async throws(SocialServiceError) -> SocialProfile {
        try await simulate()
        if userId == Profile.sample.id {
            return SocialProfile(
                profileId: userId, followersCount: followers.count,
                followingCount: following.values.filter { $0 == .accepted }.count,
                followStatus: .me, followsMe: .me, canView: true, isBlocked: false, pendingRequests: requestList.count
            )
        }
        let status = following[userId] ?? .none
        let isCrewMate = Profile.crewSamples.contains { $0.id == userId }
        return SocialProfile(
            profileId: userId, followersCount: 7, followingCount: 4, followStatus: status,
            followsMe: followers.contains { $0.id == userId } ? .accepted : .none,
            canView: status == .accepted || isCrewMate, isBlocked: blocked.contains(userId), pendingRequests: 0
        )
    }

    func person(userId: UUID) async throws(SocialServiceError) -> PersonSummary {
        try await simulate()
        if let person = (people + requestList + followers).first(where: { $0.id == userId }) { return person }
        if let profile = Profile.crewSamples.first(where: { $0.id == userId }) { return PersonSummary(profile) }
        throw .notFound
    }

    func search(_ query: String) async throws(SocialServiceError) -> [PersonSummary] {
        try await simulate()
        let q = query.trimmingCharacters(in: .whitespaces).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard q.count >= 2 else { return [] }
        return people
            .filter { !blocked.contains($0.id) && ($0.username.hasPrefix(q) || $0.displayName.lowercased().contains(q)) }
            .map { var person = $0; person.followStatus = following[$0.id] ?? .none; return person }
    }

    func follow(userId: UUID) async throws(SocialServiceError) -> FollowStatus {
        try await simulate()
        guard !blocked.contains(userId) else { throw .notFound }
        let username = people.first { $0.id == userId }?.username ?? ""
        let status: FollowStatus = following[userId] ?? (username.hasPrefix("auto") ? .accepted : .pending)
        following[userId] = status
        return status
    }

    func unfollow(userId: UUID) async throws(SocialServiceError) {
        try await simulate()
        following[userId] = nil
    }

    func requests() async throws(SocialServiceError) -> [PersonSummary] {
        try await simulate()
        return requestList
    }

    func respond(to followerId: UUID, accept: Bool) async throws(SocialServiceError) {
        try await simulate()
        guard let index = requestList.firstIndex(where: { $0.id == followerId }) else { throw .notFound }
        let person = requestList.remove(at: index)
        if accept { followers.insert(person, at: 0) }
    }

    func removeFollower(_ followerId: UUID) async throws(SocialServiceError) {
        try await simulate()
        followers.removeAll { $0.id == followerId }
    }

    func list(_ list: FollowList, of userId: UUID) async throws(SocialServiceError) -> [PersonSummary] {
        try await simulate()
        switch list {
        case .followers:
            return followers.map { var person = $0; person.followStatus = following[$0.id] ?? .none; return person }
        case .following:
            return people.filter { following[$0.id] == .accepted }.map { var person = $0; person.followStatus = .accepted; return person }
        }
    }

    func block(userId: UUID) async throws(SocialServiceError) {
        try await simulate()
        blocked.insert(userId)
        following[userId] = nil
        followers.removeAll { $0.id == userId }
    }

    func unblock(userId: UUID) async throws(SocialServiceError) {
        try await simulate()
        blocked.remove(userId)
    }

    func report(userId: UUID, reason: UserReportReason, note: String?) async throws(SocialServiceError) {
        try await simulate()
        reports.append((userId, reason))
    }

    private func simulate() async throws(SocialServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}
