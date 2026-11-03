import Foundation
import Testing
@testable import GSPOT

@MainActor
struct GamificationTests {
    private func duel(status: String, createdAgo: TimeInterval, endsIn: TimeInterval? = nil) -> Duel {
        Duel(
            id: UUID(), groupId: UUID(), challengerId: UUID(), opponentId: UUID(), length: .day, status: status,
            createdAt: .now.addingTimeInterval(-createdAgo), startsAt: endsIn.map { _ in .now.addingTimeInterval(-60) },
            endsAt: endsIn.map { .now.addingTimeInterval($0) }, challengerBest: nil, opponentBest: nil, winnerId: nil
        )
    }

    @Test func duelPhasesFollowTheClock() {
        #expect(duel(status: "pending", createdAgo: 3_600).phase() == .pending)
        #expect(duel(status: "pending", createdAgo: 90_000).phase() == .closed, "An unanswered challenge lapses after a day")
        #expect(duel(status: "accepted", createdAgo: 3_600, endsIn: 600).phase() == .running)
        #expect(duel(status: "accepted", createdAgo: 90_000, endsIn: -1).phase() == .ended)
        #expect(duel(status: "declined", createdAgo: 60).phase() == .closed)
    }

    @Test func skillLevelsClimbInOrder() {
        #expect(SkillLevel.rookie.next == .regular)
        #expect(SkillLevel.legend.next == nil)
        let minimums = SkillLevel.allCases.map(\.minimumAverage)
        #expect(minimums == minimums.sorted())
    }

    @Test func unknownLevelsAndBadgesDontBreakDecoding() throws {
        let stats = try JSONDecoder().decode(ProfileStats.self, from: Data(#"{"best_score":90,"perfect_count":0,"recent_average":82.5,"scored_count":4,"skill_level":"grandmaster"}"#.utf8))
        #expect(stats.skillLevel == nil)
        let badge = EarnedBadge(badge: "night_owl", earnedAt: .now)
        #expect(badge.kind == nil)
    }

    @Test func newBadgeIsAnnouncedOnce() async {
        let store = LocalStore.ephemeral()
        let model = BadgesModel(profiles: MockProfileService(), store: store, userId: Profile.sample.id)
        await model.load()
        #expect(model.unlocked == .crowned, "The newest unseen badge gets its moment")
        model.unlockDismissed()
        await model.load()
        #expect(model.unlocked == nil)
    }
}
