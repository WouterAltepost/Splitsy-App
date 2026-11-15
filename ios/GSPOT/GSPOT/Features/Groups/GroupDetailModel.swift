import Foundation
import Observation
import UIKit

/// One crew: members, the running round with its top 3, recent splits and past winners.
/// Follows Realtime while the screen is open and refetches when a round ends (the server then starts the next).
@Observable @MainActor
final class GroupDetailModel {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
        /// Removed by the owner, or left from another device.
        case removed
    }

    private(set) var state: State
    private(set) var crew: Crew?
    private(set) var competition: Competition?
    private(set) var standings: [Standing] = []
    /// `nil` while loading.
    private(set) var splits: [Scan]?
    private(set) var past: [PastCompetition] = []
    /// Open challenges, running duels and recent results. `nil` while loading.
    private(set) var duels: [Duel]?
    var isChallengePresented = false
    /// The duel an action is running for, for its spinner.
    private(set) var workingDuel: UUID?
    private(set) var pastFailed = false
    /// The winner moment to show, once per competition per device.
    var celebration: PastCompetition?
    /// A failed action (leave, remove, new code), shown as an alert.
    var actionError: String?
    private(set) var isWorking = false
    /// What the busy pill says while `isWorking`.
    private(set) var workingLabel = "Working…"
    /// Set after leaving, so the view pops.
    private(set) var didLeave = false

    let crewId: UUID
    let me: UUID
    let groups: any GroupService
    let competitions: any CompetitionService
    let scans: any ScanService
    let photos: any PhotoService
    private let store: LocalStore
    private var refreshTask: Task<Void, Never>?

    init(
        crewId: UUID,
        initialCrew: Crew?,
        me: UUID,
        groups: any GroupService,
        competitions: any CompetitionService,
        scans: any ScanService,
        photos: any PhotoService,
        store: LocalStore
    ) {
        self.crewId = crewId
        self.crew = initialCrew
        self.competition = initialCrew?.currentCompetition()
        self.me = me
        self.groups = groups
        self.competitions = competitions
        self.scans = scans
        self.photos = photos
        self.store = store
        self.state = initialCrew == nil ? .loading : .loaded
    }

    var isOwner: Bool { crew?.isOwner(me) ?? false }

    /// Only the three best with a counted night, for the card.
    var podium: [Standing] { Array(standings.filter(\.hasScored).prefix(3)) }

    /// A challenge waiting for your answer: the one duel thing worth showing on the crew page itself.
    var challengeForMe: Duel? {
        duels?.first { $0.opponentId == me && $0.phase() == .pending }
    }

    func member(_ userId: UUID) -> CrewMember? { crew?.member(userId) }

    // MARK: Loading

    func load() async {
        if crew == nil { state = .loading }
        await refresh(showsErrors: true)
    }

    func refresh(showsErrors: Bool = false) async {
        let crew: Crew?
        do {
            crew = try await groups.crew(id: crewId)
        } catch GroupServiceError.notMember {
            state = .removed
            return
        } catch {
            if showsErrors, self.crew == nil { state = .failed(error.errorDescription ?? "Couldn't load this crew.") }
            return
        }
        guard let crew else {
            state = .removed
            return
        }
        self.crew = crew
        state = .loaded

        let competition = try? await competitions.current(crewId: crewId)
        self.competition = competition
        if let competition, competition.status() != .upcoming {
            standings = (try? await competitions.standings(competitionId: competition.id)) ?? standings
        } else {
            standings = []
        }

        splits = (try? await groups.recentSplits(memberIds: crew.memberIds)) ?? splits ?? []
        duels = (try? await competitions.duels(crewId: crewId)) ?? duels ?? []

        do {
            past = try await competitions.past(crewId: crewId)
            pastFailed = false
        } catch {
            pastFailed = past.isEmpty
        }
        checkCelebration()
    }

    /// Coalesces bursts of Realtime events into one refetch.
    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    // MARK: Live

    /// Runs for as long as the screen is visible (the view's `.task`): Realtime plus a refetch when the competition
    /// starts or ends, so the leaderboard and the winner moment arrive without pulling to refresh.
    func followLive() async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.followRealtime() }
            group.addTask { await self.refreshAtCompetitionBoundaries() }
        }
    }

    private func followRealtime() async {
        while !Task.isCancelled {
            guard let memberIds = crew?.memberIds, !memberIds.isEmpty else {
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            for await event in groups.liveUpdates(crewId: crewId, memberIds: memberIds) {
                switch event {
                case .scanChanged:
                    scheduleRefresh()
                case .membersChanged:
                    await refresh()
                }
                // A new member list needs a new scans filter: resubscribe.
                if Set(crew?.memberIds ?? []) != Set(memberIds) || state == .removed { break }
            }
            if state == .removed { return }
            // The stream ended on its own (subscribe failed, network): try again shortly.
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func refreshAtCompetitionBoundaries() async {
        while !Task.isCancelled {
            guard let competition else {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                continue
            }
            let next = competition.status() == .upcoming ? competition.startsAt : competition.endsAt
            do {
                // Capped at a day: an ongoing leaderboard "ends" centuries from now.
                try await Task.sleep(for: .seconds(min(86_400, max(1, next.timeIntervalSinceNow + 1))))
            } catch {
                return
            }
            await refresh()
        }
    }

    // MARK: Celebration

    private func checkCelebration() {
        guard celebration == nil, let latest = past.first, !latest.winners.isEmpty,
              !store.hasSeenCelebration(for: latest.id) else { return }
        // Only for competitions this user was around for, not ones that ended before they joined.
        if let joined = member(me)?.joinedAt, joined >= latest.competition.endsAt { return }
        celebration = latest
    }

    func celebrationDismissed() {
        if let celebration { store.markCelebrationSeen(for: celebration.id) }
        celebration = nil
    }

    // MARK: Actions

    func leave() async {
        workingLabel = "Leaving crew…"
        isWorking = true
        defer { isWorking = false }
        do {
            try await groups.leave(crewId: crewId)
            didLeave = true
        } catch {
            actionError = error.errorDescription
        }
    }

    func remove(_ member: CrewMember) async {
        workingLabel = "Removing \(CompetitionCopy.firstName(member.profile.displayName))…"
        isWorking = true
        defer { isWorking = false }
        do {
            try await groups.removeMember(crewId: crewId, userId: member.userId)
            crew?.members.removeAll { $0.userId == member.userId }
            await refresh()
        } catch {
            actionError = error.errorDescription
        }
    }

    func regenerateCode() async {
        workingLabel = "Making a new code…"
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await groups.regenerateCode(crewId: crewId)
            await refresh()
        } catch {
            actionError = error.errorDescription
        }
    }

    // MARK: Duels

    /// Members you could challenge: everyone but you.
    var challengeable: [CrewMember] {
        (crew?.sortedMembers ?? []).filter { $0.userId != me }
    }

    func respond(to duel: Duel, accept: Bool) async {
        workingDuel = duel.id
        defer { workingDuel = nil }
        do {
            try await competitions.respond(duelId: duel.id, accept: accept)
            await reloadDuels()
        } catch {
            actionError = error.errorDescription
        }
    }

    func takeBack(_ duel: Duel) async {
        workingDuel = duel.id
        defer { workingDuel = nil }
        do {
            try await competitions.cancelDuel(id: duel.id)
            await reloadDuels()
        } catch {
            actionError = error.errorDescription
        }
    }

    func challengeSent() {
        isChallengePresented = false
        Task { await reloadDuels() }
    }

    private func reloadDuels() async {
        duels = (try? await competitions.duels(crewId: crewId)) ?? duels
    }

    // MARK: Crew photo

    /// True while a new crew photo uploads, for the spinner on the header.
    private(set) var isPhotoSaving = false

    /// Owner only. Uploads, points the crew at the new photo, then removes the old file.
    func setPhoto(_ image: UIImage) async {
        guard let crew else { return }
        isPhotoSaving = true
        defer { isPhotoSaving = false }
        do {
            let path = try await photos.upload(image, to: .crewPhotos, folder: crew.id)
            try await groups.setPhoto(crewId: crew.id, path: path)
            let old = crew.photoPath
            self.crew?.photoPath = path
            if let old { await photos.remove(bucket: .crewPhotos, path: old) }
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the crew photo."
        }
    }

    func removePhoto() async {
        guard let crew, let old = crew.photoPath else { return }
        isPhotoSaving = true
        defer { isPhotoSaving = false }
        do {
            try await groups.setPhoto(crewId: crew.id, path: nil)
            self.crew?.photoPath = nil
            await photos.remove(bucket: .crewPhotos, path: old)
        } catch {
            actionError = error.errorDescription
        }
    }

    /// After the owner changed the prize or the round length.
    func settingsSaved() {
        Task { await refresh() }
    }

    // MARK: After a custom round

    /// The owner sees "set new dates or keep it ongoing" once a custom round has ended.
    var showsRoundChoice: Bool { isOwner && crew?.roundChoicePending == true }
    private(set) var isKeepingOngoing = false

    /// "Keep it ongoing": the leaderboard already runs without an end; this only answers the question.
    func keepOngoing() async {
        guard let crew else { return }
        isKeepingOngoing = true
        defer { isKeepingOngoing = false }
        do {
            try await groups.dismissRoundChoice(crewId: crew.id)
            self.crew?.roundChoicePending = false
        } catch {
            actionError = error.errorDescription
        }
    }
}
