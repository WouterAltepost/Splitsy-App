import Foundation
import Testing
@testable import GSPOT

/// Feedback round 6 (2026-11-15): suggested bars, map tips and the new badges.
@MainActor
struct SuggestedBarTests {
    @Test func aNewBarIsASuggestion() async throws {
        let bars = MockBarService(latency: .zero)
        let result = try await bars.addBar(NewBar(name: "The Corner House", address: nil, lat: 52.1, lng: 4.1, country: "NL"))
        guard case .added(let bar) = result else {
            Issue.record("Expected a new bar")
            return
        }
        #expect(bar.isPending)
    }

    @Test func pendingDecodesAndOldRowsAreLive() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let base = #""id":"C0FFEE00-0000-4000-8000-0000000000B1","name":"X","address":null,"lat":52,"lng":4,"status":"unconfirmed","confirmed_at":null,"created_by":null,"created_at":"2026-11-15T10:00:00Z""#
        let pending = try decoder.decode(Bar.self, from: Data("{\(base),\"pending_review\":true}".utf8))
        let old = try decoder.decode(Bar.self, from: Data("{\(base)}".utf8))
        #expect(pending.isPending)
        #expect(!old.isPending, "Rows without the column (nearest_bars) are live bars")
    }

    @Test func theCountryGoesToTheServer() throws {
        let data = try JSONEncoder().encode(NewBar(name: "X", address: nil, lat: 1, lng: 2, country: "IE"))
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"country\":\"IE\""))
    }
}

struct MapTipNoticeTests {
    private func notice(_ kind: MapTipNotice.Kind, _ outcome: MapTipNotice.Outcome, strikes: Int = 0, locked: Date? = nil) -> MapTipNotice {
        MapTipNotice(id: UUID(), kind: kind, barName: "The Stag", outcome: outcome, decidedAt: .now, strikes: strikes, lockedUntil: locked)
    }

    @Test func confirmedTipsThank() {
        #expect(notice(.suggestion, .confirmed).title == "The Stag is on the map")
        #expect(notice(.report, .confirmed).title == "The Stag is off the map")
        #expect(notice(.suggestion, .confirmed).message.contains("Scout"))
    }

    @Test func rejectedTipsWarnWithTheCount() {
        let first = notice(.suggestion, .rejected, strikes: 1)
        #expect(first.title == "The Stag wasn't added")
        #expect(first.message.contains("1 of 3"))
        #expect(first.message.contains("account being removed"))
        let locked = notice(.report, .rejected, strikes: 3, locked: .now.addingTimeInterval(86_400 * 30))
        #expect(locked.title == "The Stag stays on the map")
        #expect(locked.message.contains("paused until"))
    }
}

struct NewBadgeTests {
    @Test func everyNewBadgeDecodes() {
        let raw = ["abroad", "st_patricks", "sunday_session", "explorer", "clean_25", "clean_50", "clean_100",
                   "round_winner", "dynasty", "scout", "pathfinder", "cartographer"]
        for name in raw {
            #expect(BadgeKind(rawValue: name) != nil, "\(name)")
        }
        #expect(BadgeKind.allCases.count == 17)
    }

    @Test func noBadgeRewardsPintCounts() {
        for kind in BadgeKind.allCases {
            #expect(!kind.detail.lowercased().contains("pint"), "\(kind)")
            #expect(!kind.title.lowercased().contains("pint"), "\(kind)")
        }
    }
}
