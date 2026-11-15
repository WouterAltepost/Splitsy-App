import Foundation
import Testing
@testable import GSPOT

/// Feedback round 4 (2026-11-15): Scan as a real tab, custom and ongoing rounds, favourites.
@MainActor
struct ScanTabTests {
    @Test func scanIsARealTabAndClosingGoesBack() {
        let model = MainTabModel(selectedTab: .groups)
        model.select(.scan)
        #expect(model.selectedTab == .scan, "The tab bar's selection stays on Scan")
        model.closeScanner()
        #expect(model.selectedTab == .groups)
        #expect(model.scannerClosedCount == 1, "Leaving the scanner refreshes screens that list scans")
    }

    @Test func leavingScanByAnotherTabAlsoCountsAsClosing() {
        let model = MainTabModel(selectedTab: .map)
        model.select(.scan)
        model.select(.profile)
        #expect(model.selectedTab == .profile)
        #expect(model.scannerClosedCount == 1)
    }
}

@MainActor
struct CustomRoundTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    @Test func customDatesCoverWholeDays() {
        let first = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15))!
        let last = calendar.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 9))!
        let dates = CustomRoundDates.days(from: first, to: last, calendar: calendar)
        #expect(dates.start == calendar.date(from: DateComponents(year: 2026, month: 11, day: 20)))
        #expect(dates.end == calendar.date(from: DateComponents(year: 2026, month: 11, day: 23)), "Ends after the last day")
    }

    @Test func aRunningCustomRoundPrefillsItsDays() {
        let start = Date.now.addingTimeInterval(-86_400 * 2)
        var round = Competition.sample
        round.startsAt = start
        round.endsAt = Calendar.current.date(byAdding: .day, value: 5, to: Calendar.current.startOfDay(for: .now))!
        round.roundKind = .custom
        let choice = RoundChoice(length: .custom, current: round)
        #expect(choice.firstDay == Calendar.current.startOfDay(for: start))
        #expect(choice.dayCount == 7)
        #expect(choice.isValid)
    }

    @Test func customRoundsMustEndInTheFuture() {
        var choice = RoundChoice(length: .custom)
        choice.firstDay = Calendar.current.date(byAdding: .day, value: -10, to: Calendar.current.startOfDay(for: .now))!
        choice.lastDay = Calendar.current.date(byAdding: .day, value: -3, to: choice.firstDay)!
        #expect(!choice.isValid)
        choice.length = .ongoing
        #expect(choice.isValid, "Only custom rounds have dates to check")
    }

    @Test func ongoingRoundsReadAsOngoing() {
        var round = Competition.sample
        round.roundKind = .ongoing
        #expect(round.displayTitle == "Ongoing")
        #expect(CompetitionCopy.roundSubtitle(round).hasPrefix("Ongoing"))
        #expect(CompetitionCopy.rounds(.ongoing, current: round) == "Ongoing, no end date")
        #expect(CompetitionCopy.rounds(.week, current: nil) == "Rounds of 1 week, back to back")
    }

    @Test func roundsWithoutAKindAreTimed() throws {
        let json = #"{"id":"C0FFEE00-0000-4000-8000-0000000000C1","group_id":"C0FFEE00-0000-4000-8000-000000000001","title":"Round 1","prize_text":null,"starts_at":"2026-11-01T00:00:00Z","ends_at":"2026-12-01T00:00:00Z","top_n":5,"min_nights":3,"created_by":null,"created_at":"2026-11-01T00:00:00Z","round_number":1}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let round = try decoder.decode(Competition.self, from: Data(json.utf8))
        #expect(round.roundKind == nil)
        #expect(!round.isOngoing)
    }

    @Test func ownersGetARoundEndNoticeForCustomRoundsOnly() {
        var crew = Crew.sample
        crew.roundLength = .custom
        var round = Competition.sample
        round.roundKind = .custom
        crew.competitions = [round]
        let me = Profile.sample.id
        #expect(RoundEndNotice.plan(for: [crew], me: me).map(\.crewId) == [crew.id])
        #expect(RoundEndNotice.plan(for: [crew], me: Profile.crewSamples[1].id).isEmpty, "Members aren't asked")
        crew.roundLength = .month
        #expect(RoundEndNotice.plan(for: [crew], me: me).isEmpty)
    }

    @Test func everySplitAddsToThePoints() {
        #expect(CompetitionCopy.splits(1) == "1 split")
        #expect(CompetitionCopy.splits(12) == "12 splits")
        #expect(CompetitionCopy.pointsRule.contains("Every scored split"))
    }
}

@MainActor
struct FavoriteBarTests {
    @Test func favouritesFilterAndCount() async {
        let bars = MockBarService(latency: .zero)
        let model = MapModel(barService: bars, location: MockLocationService(permission: .allowed))
        await model.favorites.load()
        #expect(model.favorites.contains(Bar.samples[0].id))
        model.toggleFavoritesOnly()
        #expect(model.activeFilterCount == 1)
        await model.favorites.toggle(Bar.samples[1].id)
        #expect(bars.favorites == [Bar.samples[0].id, Bar.samples[1].id], "Saved to the account")
        await model.favorites.toggle(Bar.samples[0].id)
        #expect(!model.favorites.contains(Bar.samples[0].id))
        model.clearFilters()
        #expect(!model.favoritesOnly)
    }

    @Test func aFailedSaveRollsBack() async {
        let bars = MockBarService(latency: .zero, failure: .network)
        let favorites = BarFavorites(bars: bars)
        await favorites.toggle(Bar.samples[2].id)
        #expect(!favorites.contains(Bar.samples[2].id))
        #expect(favorites.errorMessage != nil)
    }
}
