import Foundation
import Testing
@testable import GSPOT

/// Pre-TestFlight feedback (2026-11-12): map filters, the profile's recent-form sentence, the scanner level.
@MainActor
struct MapFilterTests {
    private func model() -> MapModel {
        MapModel(barService: MockBarService(), location: MockLocationService(permission: .allowed))
    }

    @Test func topRatedNeedsEightFromAtLeastThreeRatings() {
        var bar = Bar.samples[0]
        bar.ratingAvg = 8.0
        bar.ratingCount = 3
        #expect(bar.isTopRated)
        bar.ratingCount = 2
        #expect(!bar.isTopRated)
        bar.ratingCount = 3
        bar.ratingAvg = 7.9
        #expect(!bar.isTopRated)
    }

    @Test func countsAndClearsEveryKindOfFilter() {
        let model = model()
        #expect(!model.hasFilters)
        model.toggle(.food)
        model.toggle(.liveMusic)
        model.toggleTopRated()
        #expect(model.activeFilterCount == 3)
        model.toggle(.food)
        #expect(model.activeFilterCount == 2)
        model.clearFilters()
        #expect(!model.hasFilters)
        #expect(!model.topRatedOnly)
    }

    @Test func featureRawValuesMatchTheRPC() {
        #expect(BarFeature.allCases.map(\.rawValue) == ["terrace", "football", "food", "live_music"])
    }
}

@MainActor
struct RecentFormTests {
    private func history(_ scores: [Int]) -> [SplitPoint] {
        scores.enumerated().map { index, score in
            SplitPoint(scanId: UUID(), createdAt: Date(timeIntervalSince1970: Double(index) * 3_600), score: score, tier: nil, atBar: true)
        }
    }

    @Test func noSentenceUntilThereIsSomethingToCompare() {
        #expect(RecentSplitsCard.form(for: history([70, 80, 90, 60, 75])) == nil)
    }

    @Test func comparesTheLastFiveWithTheFiveBefore() {
        let up = RecentSplitsCard.form(for: history([60, 60, 60, 60, 60, 70, 70, 70, 70, 70]))
        #expect(up?.isUp == true)
        #expect(up?.text.contains("up 10") == true)

        let down = RecentSplitsCard.form(for: history([80, 80, 80, 80, 80, 70, 70, 70, 70, 70]))
        #expect(down?.isUp == false)
        #expect(down?.text.contains("down 10") == true)

        let steady = RecentSplitsCard.form(for: history([70, 70, 70, 70, 70, 72, 72, 72, 72, 72]))
        #expect(steady?.text.hasPrefix("Steady") == true)
    }
}

@MainActor
struct DeviceLevelTests {
    @Test func uprightIsLevelAndTiltedIsNot() {
        #expect(DeviceLevel(fixed: .upright).isLevel)
        #expect(!DeviceLevel(fixed: .init(roll: 0, pitch: 0.17)).isLevel)
        #expect(!DeviceLevel(fixed: .init(roll: 0.1, pitch: 0)).isLevel)
    }
}
