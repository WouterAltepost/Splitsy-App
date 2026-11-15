import Foundation

/// Someone else's profile (feedback round 5): their follow state, and once you may see it (you follow them and they
/// accepted, or you share a crew) the same stats, charts, bars, badges and splits as your own profile.
@Observable @MainActor
final class UserProfileModel {
    enum State: Equatable {
        case loading
        case loaded(SocialProfile)
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var person: PersonSummary
    /// The follow button (or Accept / Decline) is waiting for the server.
    private(set) var isWorking = false
    var actionError: String?
    var isUnfollowConfirmPresented = false
    var isBlockConfirmPresented = false
    var isReportPresented = false
    private(set) var hasReported = false

    /// The cards, created once the profile is visible.
    private(set) var stats: ProfileStatsModel?
    private(set) var insights: ProfileInsightsModel?
    private(set) var badges: BadgesModel?
    private(set) var history: ScanHistoryModel?

    let me: UUID
    private let social: any SocialService
    private let profiles: any ProfileService
    private let scans: any ScanService
    private let bars: any BarService
    private let store: LocalStore

    init(person: PersonSummary, me: UUID, environment: AppEnvironment) {
        self.person = person
        self.me = me
        self.social = environment.social
        self.profiles = environment.profiles
        self.scans = environment.scans
        self.bars = environment.bars
        self.store = environment.store
    }

    var firstName: String { CompetitionCopy.firstName(person.displayName) }

    var profile: SocialProfile? {
        if case .loaded(let profile) = state { profile } else { nil }
    }

    var canView: Bool { profile?.canView ?? false }

    func load() async {
        do {
            let loaded = try await social.profile(userId: person.id)
            state = .loaded(loaded)
            person.followStatus = loaded.followStatus
            if loaded.canView { await loadCards() }
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load this profile.")
        }
    }

    private func loadCards() async {
        if stats == nil {
            stats = ProfileStatsModel(profiles: profiles, userId: person.id)
            insights = ProfileInsightsModel(profiles: profiles, userId: person.id)
            badges = BadgesModel(profiles: profiles, bars: bars, store: store, userId: person.id, isMe: false)
            history = ScanHistoryModel(service: scans, userId: person.id)
        }
        async let stats: Void? = stats?.load()
        async let insights: Void? = insights?.load()
        async let badges: Void? = badges?.load()
        async let history: Void? = history?.load()
        _ = await (stats, insights, badges, history)
    }

    // MARK: Follow

    /// The big button: Follow, or (when already asked or following) a confirmation first.
    func followButtonTapped() {
        guard let profile, !isWorking else { return }
        if profile.isBlocked {
            Task { await unblock() }
            return
        }
        switch profile.followStatus {
        case .none: Task { await follow() }
        case .pending, .accepted: isUnfollowConfirmPresented = true
        case .me: break
        }
    }

    func follow() async {
        await work {
            let status = try await self.social.follow(userId: self.person.id)
            self.update { $0.followStatus = status }
            if status == .accepted { await self.load() }
        }
    }

    /// Unfollows, or takes back a request.
    func unfollow() async {
        await work {
            try await self.social.unfollow(userId: self.person.id)
            await self.load()
        }
    }

    /// They asked to follow you.
    func respond(accept: Bool) async {
        await work {
            try await self.social.respond(to: self.person.id, accept: accept)
            self.update { $0.followsMe = accept ? .accepted : .none }
            if accept { self.update { $0.followersCount += 1 } }
        }
    }

    func removeFollower() async {
        await work {
            try await self.social.removeFollower(self.person.id)
            self.update {
                $0.followsMe = .none
                $0.followersCount = max(0, $0.followersCount - 1)
            }
        }
    }

    // MARK: Block and report

    func block() async {
        await work {
            try await self.social.block(userId: self.person.id)
            await self.load()
        }
    }

    func unblock() async {
        await work {
            try await self.social.unblock(userId: self.person.id)
            self.update { $0.isBlocked = false }
        }
    }

    func report(_ reason: UserReportReason) async {
        await work {
            try await self.social.report(userId: self.person.id, reason: reason, note: nil)
            self.hasReported = true
        }
    }

    // MARK: Helpers

    private func update(_ change: (inout SocialProfile) -> Void) {
        guard case .loaded(var profile) = state else { return }
        change(&profile)
        state = .loaded(profile)
        person.followStatus = profile.followStatus
    }

    private func work(_ action: @escaping () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await action()
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? "Try again."
        }
    }
}
