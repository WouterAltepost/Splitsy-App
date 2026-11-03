import CoreLocation
import Foundation

/// One row of `profile_split_history`: a scored split, for the profile charts.
nonisolated struct SplitPoint: Codable, Hashable, Identifiable, Sendable {
    let scanId: UUID
    let createdAt: Date
    let score: Int
    let tier: Tier?
    let atBar: Bool

    var id: UUID { scanId }

    enum CodingKeys: String, CodingKey {
        case scanId = "scan_id"
        case createdAt = "created_at"
        case score
        case tier
        case atBar = "at_bar"
    }

    init(scanId: UUID, createdAt: Date, score: Int, tier: Tier?, atBar: Bool) {
        self.scanId = scanId
        self.createdAt = createdAt
        self.score = score
        self.tier = tier
        self.atBar = atBar
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scanId = try container.decode(UUID.self, forKey: .scanId)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        score = try container.decode(Int.self, forKey: .score)
        // A tier added later reads as unknown rather than failing the chart.
        tier = (try? container.decodeIfPresent(Tier.self, forKey: .tier)) ?? nil
        atBar = try container.decode(Bool.self, forKey: .atBar)
    }
}

/// One row of `profile_bars`: a bar where the user split a G, with their best there.
nonisolated struct ProfileBar: Codable, Hashable, Identifiable, Sendable {
    let barId: UUID
    let name: String
    let address: String?
    let lat: Double
    let lng: Double
    let splitCount: Int
    let bestScore: Int
    let lastSplitAt: Date
    let holdsCrown: Bool

    var id: UUID { barId }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }

    enum CodingKeys: String, CodingKey {
        case barId = "bar_id"
        case name
        case address
        case lat
        case lng
        case splitCount = "split_count"
        case bestScore = "best_score"
        case lastSplitAt = "last_split_at"
        case holdsCrown = "holds_crown"
    }
}

/// The chart and bar data behind the profile, loaded together.
nonisolated struct ProfileInsights: Equatable, Sendable {
    let history: [SplitPoint]
    let bars: [ProfileBar]

    static let empty = ProfileInsights(history: [], bars: [])
}

extension SplitPoint {
    /// Six weeks of splits that slowly get better, for previews and the mock service.
    static let samples: [SplitPoint] = {
        let scores = [48, 62, 55, 71, 66, 74, 58, 79, 83, 69, 77, 88, 72, 91, 84, 80, 95, 86, 100, 89, 78, 92, 87]
        return scores.enumerated().map { index, score in
            SplitPoint(
                scanId: UUID(),
                createdAt: .now.addingTimeInterval(-86_400 * Double(42 - index * 2) - 3_600 * 3),
                score: score,
                tier: Tier.sample(for: score),
                atBar: index % 5 != 3
            )
        }
    }()
}

extension ProfileBar {
    static let samples: [ProfileBar] = [
        ProfileBar(barId: Bar.samples[0].id, name: Bar.samples[0].name, address: Bar.samples[0].address,
                   lat: Bar.samples[0].lat, lng: Bar.samples[0].lng, splitCount: 9, bestScore: 100,
                   lastSplitAt: .now.addingTimeInterval(-86_400 * 2), holdsCrown: true),
        ProfileBar(barId: Bar.samples[1].id, name: Bar.samples[1].name, address: Bar.samples[1].address,
                   lat: Bar.samples[1].lat, lng: Bar.samples[1].lng, splitCount: 5, bestScore: 91,
                   lastSplitAt: .now.addingTimeInterval(-86_400 * 9), holdsCrown: false),
        ProfileBar(barId: Bar.samples[2].id, name: Bar.samples[2].name, address: Bar.samples[2].address,
                   lat: Bar.samples[2].lat, lng: Bar.samples[2].lng, splitCount: 2, bestScore: 74,
                   lastSplitAt: .now.addingTimeInterval(-86_400 * 20), holdsCrown: false),
    ]
}

nonisolated extension Tier {
    /// Approximates the server's tier for a score, for sample data only. The server decides real tiers.
    static func sample(for score: Int) -> Tier {
        switch score {
        case 100: .perfect
        case 85...: .excellent
        case 65...: .good
        case 40...: .decent
        default: .miss
        }
    }
}
