import CoreLocation
import Foundation

nonisolated enum BarStatus: String, Codable, Sendable {
    /// Added by someone, nobody has scored a scan there yet.
    case unconfirmed
    /// Someone scored a scan there (set by `score-scan`).
    case confirmed
}

nonisolated enum BarSource: String, Codable, Sendable {
    /// Added in the app with "Add a bar".
    case user
    /// Imported from OpenStreetMap and researched by `import-bars`.
    case osm
}

/// A row of `bars`. Readable by every signed-in user; written only by RPCs, `score-scan` and `import-bars`.
/// The fields after `createdAt` are optional because `nearest_bars` doesn't return them.
nonisolated struct Bar: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let address: String?
    let lat: Double
    let lng: Double
    let status: BarStatus
    let confirmedAt: Date?
    let createdBy: UUID?
    let createdAt: Date
    var source: BarSource? = nil
    var ratingCount: Int? = nil
    var ratingAvg: Double? = nil
    /// Nil means nobody knows yet. Seeded from OpenStreetMap, set and corrected by users (`set_bar_feature`).
    var hasTerrace: Bool? = nil
    var showsFootball: Bool? = nil
    var servesFood: Bool? = nil
    var hasLiveMusic: Bool? = nil
    /// A suggested bar still being checked (feedback round 6): only its suggester sees it, and splits there count
    /// once it's approved.
    var pendingReview: Bool? = nil
    /// OpenStreetMap-style opening hours ("Mo-Th 16:00-01:00; Fr-Sa 12:00-03:00"), set in the founders portal or
    /// seeded from OpenStreetMap (phase 10). Nil when unknown.
    var openingHours: String? = nil

    var isPending: Bool { pendingReview == true }

    /// Pins show the rating once a bar has at least this many, so one opinion doesn't label a bar.
    static let ratingsForBadge = 3
    /// The "Top rated" map filter: a pin rating (see `badgeRating`) of at least this, out of 10.
    static let topRatedThreshold = 8.0

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case address
        case lat
        case lng
        case status
        case confirmedAt = "confirmed_at"
        case createdBy = "created_by"
        case createdAt = "created_at"
        case source
        case ratingCount = "rating_count"
        case ratingAvg = "rating_avg"
        case hasTerrace = "has_terrace"
        case showsFootball = "shows_football"
        case servesFood = "serves_food"
        case hasLiveMusic = "has_live_music"
        case pendingReview = "pending_review"
        case openingHours = "opening_hours"
    }

    func value(of feature: BarFeature) -> Bool? {
        switch feature {
        case .terrace: hasTerrace
        case .football: showsFootball
        case .food: servesFood
        case .liveMusic: hasLiveMusic
        }
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    /// The average for the map pin, when enough people have rated the bar.
    var badgeRating: Double? {
        guard let ratingAvg, (ratingCount ?? 0) >= Self.ratingsForBadge else { return nil }
        return ratingAvg
    }

    var isTopRated: Bool { (badgeRating ?? 0) >= Self.topRatedThreshold }
}

/// What the map can filter on. The raw value is what `set_bar_feature` takes.
nonisolated enum BarFeature: String, CaseIterable, Hashable, Sendable {
    case terrace
    case football
    case food
    case liveMusic = "live_music"

    /// The filter row and the bar sheet row.
    var label: String {
        switch self {
        case .terrace: "Terrace"
        case .football: "Football"
        case .food: "Serves food"
        case .liveMusic: "Live music"
        }
    }

    var systemImage: String {
        switch self {
        case .terrace: "sun.max"
        case .football: "soccerball"
        case .food: "fork.knife"
        case .liveMusic: "music.note"
        }
    }

    /// The line under the filter row.
    var filterDetail: String {
        switch self {
        case .terrace: "Somewhere to sit outside"
        case .football: "Matches on the screen"
        case .food: "A kitchen, not just crisps"
        case .liveMusic: "Bands or sessions, some nights"
        }
    }

    /// The question on the bar sheet.
    var question: String {
        switch self {
        case .terrace: "Has a terrace?"
        case .football: "Shows football?"
        case .food: "Serves food?"
        case .liveMusic: "Has live music?"
        }
    }
}

/// A `best_bars_nearby` row: the bar, its distance and its weighted rating.
nonisolated struct RatedBar: Decodable, Hashable, Identifiable, Sendable {
    let bar: Bar
    let distanceM: Double
    let weightedRating: Double

    var id: UUID { bar.id }

    enum CodingKeys: String, CodingKey {
        case distanceM = "distance_m"
        case weightedRating = "weighted_rating"
    }

    init(bar: Bar, distanceM: Double, weightedRating: Double) {
        self.bar = bar
        self.distanceM = distanceM
        self.weightedRating = weightedRating
    }

    init(from decoder: any Decoder) throws {
        bar = try Bar(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        distanceM = try container.decode(Double.self, forKey: .distanceM)
        weightedRating = try container.decode(Double.self, forKey: .weightedRating)
    }
}

/// A `nearest_bars` row: the bar columns plus the distance from the queried point.
nonisolated struct NearbyBar: Decodable, Hashable, Identifiable, Sendable {
    let bar: Bar
    let distanceM: Double

    var id: UUID { bar.id }

    enum CodingKeys: String, CodingKey {
        case distanceM = "distance_m"
    }

    init(bar: Bar, distanceM: Double) {
        self.bar = bar
        self.distanceM = distanceM
    }

    init(from decoder: any Decoder) throws {
        // The bar columns sit at the same level as `distance_m`.
        bar = try Bar(from: decoder)
        distanceM = try decoder.container(keyedBy: CodingKeys.self).decode(Double.self, forKey: .distanceM)
    }
}

/// The insert payload for `add_bar`.
nonisolated struct NewBar: Encodable, Hashable, Sendable {
    let name: String
    let address: String?
    let lat: Double
    let lng: Double
    /// ISO country code from Apple Maps, for the Abroad badge. The server falls back to the imported area's.
    var country: String? = nil

    enum CodingKeys: String, CodingKey {
        case name
        case address
        case lat
        case lng
        case country
    }
}

/// A `bar_crew_highlights` row: one person's best scan at a bar.
nonisolated struct CrewHighlight: Decodable, Hashable, Identifiable, Sendable {
    let scanId: UUID
    let userId: UUID
    let username: String
    let displayName: String
    let avatarColor: AvatarColor
    let score: Int
    let tier: Tier
    let mode: String
    let photoPath: String
    let createdAt: Date

    var id: UUID { scanId }
    var isUnbranded: Bool { mode == "unbranded" }

    enum CodingKeys: String, CodingKey {
        case scanId = "scan_id"
        case userId = "user_id"
        case username
        case displayName = "display_name"
        case avatarColor = "avatar_color"
        case score
        case tier
        case mode
        case photoPath = "photo_path"
        case createdAt = "created_at"
    }

    init(
        scanId: UUID,
        userId: UUID,
        username: String,
        displayName: String,
        avatarColor: AvatarColor,
        score: Int,
        tier: Tier,
        mode: String,
        photoPath: String,
        createdAt: Date
    ) {
        self.scanId = scanId
        self.userId = userId
        self.username = username
        self.displayName = displayName
        self.avatarColor = avatarColor
        self.score = score
        self.tier = tier
        self.mode = mode
        self.photoPath = photoPath
        self.createdAt = createdAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scanId = try container.decode(UUID.self, forKey: .scanId)
        userId = try container.decode(UUID.self, forKey: .userId)
        username = try container.decode(String.self, forKey: .username)
        displayName = try container.decode(String.self, forKey: .displayName)
        // Same leniency as `Profile`: an unknown color falls back instead of hiding the row.
        let rawColor = try container.decode(String.self, forKey: .avatarColor)
        avatarColor = AvatarColor(rawValue: rawColor.uppercased()) ?? .taupe
        score = try container.decode(Int.self, forKey: .score)
        tier = try container.decode(Tier.self, forKey: .tier)
        mode = try container.decode(String.self, forKey: .mode)
        photoPath = try container.decode(String.self, forKey: .photoPath)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }
}

extension Bar {
    /// Central Amsterdam: where the map opens before there's a location fix.
    static let defaultCenter = CLLocationCoordinate2D(latitude: 52.3676, longitude: 4.9041)

    static let samples: [Bar] = [
        Bar(
            id: UUID(uuidString: "0B9F4E61-1D2A-4C5B-8E3F-7A6D5C4B3A01")!,
            name: MarketingMode.pick("The Tara", marketing: "The Copper Tap"),
            address: MarketingMode.pick("Rusland 2, Amsterdam", marketing: "Nieuwmarkt, Amsterdam"),
            lat: 52.3699, lng: 4.8971,
            status: .confirmed, confirmedAt: .now, createdBy: nil, createdAt: .now,
            source: .osm, ratingCount: 14, ratingAvg: 8.6, hasTerrace: true, showsFootball: true,
            servesFood: true, hasLiveMusic: true
        ),
        Bar(
            id: UUID(uuidString: "0B9F4E61-1D2A-4C5B-8E3F-7A6D5C4B3A02")!,
            name: MarketingMode.pick("Mulligans", marketing: "The Long Room"),
            address: MarketingMode.pick("Amstel 100, Amsterdam", marketing: "Amstel, Amsterdam"),
            lat: 52.3664, lng: 4.8979,
            status: .confirmed, confirmedAt: .now, createdBy: nil, createdAt: .now,
            source: .osm, ratingCount: 5, ratingAvg: 7.9
        ),
        Bar(
            id: UUID(uuidString: "0B9F4E61-1D2A-4C5B-8E3F-7A6D5C4B3A03")!,
            name: MarketingMode.pick("O'Reilly's", marketing: "The Lantern"),
            address: MarketingMode.pick("Paleisstraat 103, Amsterdam", marketing: "Jordaan, Amsterdam"),
            lat: 52.3730, lng: 4.8905,
            status: .unconfirmed, confirmedAt: nil, createdBy: nil, createdAt: .now,
            source: .osm, ratingCount: 1, ratingAvg: 10
        ),
        Bar(
            id: UUID(uuidString: "0B9F4E61-1D2A-4C5B-8E3F-7A6D5C4B3A04")!,
            name: MarketingMode.pick("The Dubliner", marketing: "Harbour House"),
            address: MarketingMode.pick("Dusartstraat 51, Amsterdam", marketing: "De Pijp, Amsterdam"),
            lat: 52.3537, lng: 4.8929,
            status: .unconfirmed, confirmedAt: nil, createdBy: nil, createdAt: .now
        ),
    ]
}

extension CrewHighlight {
    static let samples: [CrewHighlight] = [
        CrewHighlight(
            scanId: UUID(), userId: UUID(), username: "sam", displayName: "Sam de Vries", avatarColor: .teal,
            score: 100, tier: .perfect, mode: "branded", photoPath: "", createdAt: .now.addingTimeInterval(-86_400 * 2)
        ),
        CrewHighlight(
            scanId: UUID(), userId: Profile.sample.id, username: Profile.sample.username, displayName: Profile.sample.displayName, avatarColor: .clay,
            score: 91, tier: .excellent, mode: "branded", photoPath: "", createdAt: .now.addingTimeInterval(-86_400 * 5)
        ),
        CrewHighlight(
            scanId: UUID(), userId: UUID(), username: "noor", displayName: "Noor", avatarColor: .violet,
            score: 68, tier: .good, mode: "unbranded", photoPath: "", createdAt: .now.addingTimeInterval(-86_400 * 12)
        ),
    ]
}
