import Foundation
import Testing
@testable import GSPOT

/// Feedback round 5 (2026-11-15): the map heart filters, following with requests, bar reports.
@MainActor
struct MapHeartTests {
    @Test func theHeartTurnsTheFavouritesFilterOnAndOff() async {
        let model = MapModel(barService: MockBarService(latency: .zero), location: MockLocationService(permission: .allowed))
        await model.favorites.load()
        model.tapFavorites()
        #expect(model.favoritesOnly, "Tapping the heart filters the map")
        #expect(model.activeFilterCount == 1)
        model.tapFavorites()
        #expect(!model.favoritesOnly, "Tapping it again shows every bar")
    }

    @Test func withoutFavouritesOnlyTheListOpens() async {
        let bars = MockBarService(latency: .zero)
        bars.favorites = []
        let model = MapModel(barService: bars, location: MockLocationService(permission: .allowed))
        await model.favorites.load()
        model.tapFavorites()
        #expect(!model.favoritesOnly, "An empty filter would blank the map")
    }
}

@MainActor
struct FollowTests {
    private func environment(_ social: MockSocialService) -> AppEnvironment {
        AppEnvironment.mock(profiles: MockProfileService(profiles: [.sample], latency: .zero), social: social)
    }

    @Test func followingAsksFirstAndShowsNothingYet() async {
        let social = MockSocialService(latency: .zero)
        let stranger = PersonSummary.samples[2]
        let model = UserProfileModel(person: stranger, me: Profile.sample.id, environment: environment(social))
        await model.load()
        #expect(!model.canView)
        await model.follow()
        #expect(model.profile?.followStatus == .pending)
        #expect(model.stats == nil, "No cards until they accept")
    }

    @Test func anAcceptedFollowShowsTheirProfile() async {
        let social = MockSocialService(latency: .zero)
        let friend = PersonSummary.samples[0]
        let model = UserProfileModel(person: friend, me: Profile.sample.id, environment: environment(social))
        await model.load()
        #expect(model.canView)
        #expect(model.stats != nil && model.history != nil)
    }

    @Test func unfollowingTakesBackARequest() async {
        let social = MockSocialService(latency: .zero)
        let requested = PersonSummary.samples[1]
        let model = UserProfileModel(person: requested, me: Profile.sample.id, environment: environment(social))
        await model.load()
        #expect(model.profile?.followStatus == .pending)
        await model.unfollow()
        #expect(model.profile?.followStatus == FollowStatus.none)
        #expect(social.following[requested.id] == nil)
    }

    @Test func blockingEndsTheFollow() async {
        let social = MockSocialService(latency: .zero)
        // Not a crew mate: crews you share stay visible after a block.
        let friend = PersonSummary.samples[3]
        social.following[friend.id] = .accepted
        let model = UserProfileModel(person: friend, me: Profile.sample.id, environment: environment(social))
        await model.load()
        await model.block()
        #expect(model.profile?.isBlocked == true)
        #expect(model.profile?.followStatus == FollowStatus.none)
        #expect(!model.canView)
    }

    @Test func searchNeedsTwoCharactersAndUpdatesTheRow() async {
        let social = MockSocialService(latency: .zero)
        let model = FindPeopleModel(social: social)
        model.query = "f"
        await model.search()
        #expect(model.state == .idle)
        model.query = "@fin"
        await model.search()
        guard case .loaded(let people) = model.state, let finn = people.first else {
            Issue.record("Expected a result")
            return
        }
        await model.toggleFollow(finn)
        guard case .loaded(let after) = model.state else { return }
        #expect(after.first?.followStatus == .pending)
    }

    @Test func answeringARequestTakesItOffTheList() async {
        let social = MockSocialService(latency: .zero)
        let model = FollowRequestsModel(social: social)
        await model.load()
        let first = PersonSummary.requestSamples[0]
        await model.respond(to: first, accept: true)
        guard case .loaded(let left) = model.state else { return }
        #expect(!left.contains(first))
        #expect(social.followers.first == first)
    }

    @Test func unknownFollowStatesReadAsNone() throws {
        let json = ##"{"id":"6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E21","username":"x_y","display_name":"X","avatar_color":"#5F8A8B","avatar_path":null,"follow_status":"muted"}"##
        let person = try JSONDecoder().decode(PersonSummary.self, from: Data(json.utf8))
        #expect(person.followStatus == .none)
    }
}

@MainActor
struct BarReportTests {
    @Test func reportingSendsTheNoteOnce() async {
        let bars = MockBarService(latency: .zero)
        let model = BarDetailModel(bar: Bar.samples[2], barService: bars)
        model.reportNote = "  Only wine  "
        await model.report()
        #expect(model.hasReported)
        #expect(bars.reported[Bar.samples[2].id] == "Only wine")
        await model.report()
        #expect(bars.reported.count == 1)
    }

    @Test func aFailedReportCanBeTriedAgain() async {
        let model = BarDetailModel(bar: Bar.samples[2], barService: MockBarService(latency: .zero, failure: .network))
        await model.report()
        #expect(!model.hasReported)
        #expect(model.reportError != nil)
    }
}
