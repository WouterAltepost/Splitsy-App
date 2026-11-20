import Foundation

nonisolated enum ScanStatus: String, Codable, Sendable {
    case scored, rejected, failed
}

nonisolated enum ScanMode: String, Codable, Sendable {
    /// A G was found on the glass.
    case branded
    /// No G: scored against a virtual G at the usual height ("No-G").
    case unbranded
}

nonisolated enum SplitDirection: String, Codable, Sendable {
    case on, above, below
}

/// Why `score-scan` rejected a photo. Unknown values from a newer server decode as `.other`.
nonisolated enum RejectReason: Codable, Hashable, Sendable {
    /// A screenshot, a photo of a screen or of a printed photo (phase 11).
    case notARealPhoto
    case notAStout
    case lowConfidence
    case lineNotVisible
    case gNotFound
    case badMeasurements
    /// A library photo without a capture date, or taken more than 12 hours ago (phase 11).
    case oldPhoto
    case other(String)

    init(rawValue: String) {
        switch rawValue {
        case "not_a_real_photo": self = .notARealPhoto
        case "not_a_stout": self = .notAStout
        case "low_confidence": self = .lowConfidence
        case "line_not_visible": self = .lineNotVisible
        case "g_not_found": self = .gNotFound
        case "bad_measurements": self = .badMeasurements
        case "old_photo": self = .oldPhoto
        default: self = .other(rawValue)
        }
    }

    init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var rawValue: String {
        switch self {
        case .notARealPhoto: "not_a_real_photo"
        case .notAStout: "not_a_stout"
        case .lowConfidence: "low_confidence"
        case .lineNotVisible: "line_not_visible"
        case .gNotFound: "g_not_found"
        case .badMeasurements: "bad_measurements"
        case .oldPhoto: "old_photo"
        case .other(let value): value
        }
    }
}

/// The model's raw measurements (0...1 from the top of the photo), plus what the server derived from them.
nonisolated struct ScanMeasurements: Codable, Hashable, Sendable {
    let isStoutPint: Bool?
    let glassFullyVisible: Bool?
    let gLogoVisible: Bool?
    let gTopY: Double?
    let gBottomY: Double?
    let glassRimY: Double?
    let glassBaseY: Double?
    let boundaryY: Double?
    let confidence: Double?
    let issues: [String]?
    let derived: Derived?

    /// Computed by `score-scan` for scored scans, so the app never repeats the scoring math.
    nonisolated struct Derived: Codable, Hashable, Sendable {
        let targetY: Double
        let gH: Double

        enum CodingKeys: String, CodingKey {
            case targetY = "target_y"
            case gH = "g_h"
        }
    }

    enum CodingKeys: String, CodingKey {
        case isStoutPint = "is_stout_pint"
        case glassFullyVisible = "glass_fully_visible"
        case gLogoVisible = "g_logo_visible"
        case gTopY = "g_top_y"
        case gBottomY = "g_bottom_y"
        case glassRimY = "glass_rim_y"
        case glassBaseY = "glass_base_y"
        case boundaryY = "boundary_y"
        case confidence
        case issues
        case derived
    }

    var overlay: OverlayMeasurements {
        OverlayMeasurements(gTopY: gTopY, gBottomY: gBottomY, glassRimY: glassRimY, glassBaseY: glassBaseY, boundaryY: boundaryY)
    }

    var isBlurryOrDark: Bool {
        issues?.contains { $0 == "blurry" || $0 == "too_dark" } ?? false
    }
}

/// A row of `scans`. Only `score-scan` writes them; the app reads its own and its crew's.
nonisolated struct Scan: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let clientScanId: UUID
    let userId: UUID
    let barId: UUID?
    let photoPath: String
    let lat: Double?
    let lng: Double?
    let distanceToBarM: Double?
    let atBar: Bool
    let timezone: String
    let nightKey: String
    let status: ScanStatus
    let rejectReason: RejectReason?
    let mode: ScanMode?
    let measurements: ScanMeasurements?
    let offsetRatio: Double?
    let direction: SplitDirection?
    let score: Int?
    let tier: Tier?
    let model: String?
    let createdAt: Date
    /// Filled when the query embeds `bars(name)`.
    let bar: BarName?
    /// The one crew this split counts for (phase 11); nil = all my crews. Changed with `set_scan_crew`.
    var countsForGroup: UUID? = nil

    nonisolated struct BarName: Codable, Hashable, Sendable {
        let name: String

        enum CodingKeys: String, CodingKey {
            case name
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case clientScanId = "client_scan_id"
        case userId = "user_id"
        case barId = "bar_id"
        case photoPath = "photo_path"
        case lat
        case lng
        case distanceToBarM = "distance_to_bar_m"
        case atBar = "at_bar"
        case timezone
        case nightKey = "night_key"
        case status
        case rejectReason = "reject_reason"
        case mode
        case measurements
        case offsetRatio = "offset_ratio"
        case direction
        case score
        case tier
        case model
        case createdAt = "created_at"
        case bar = "bars"
        case countsForGroup = "counts_for_group"
    }

    var isUnbranded: Bool { mode == .unbranded }

    /// The target and measured lines for `ScanPhotoOverlay`, when the scan was scored.
    var overlayLines: (target: Double, measured: Double)? {
        guard status == .scored, let target = measurements?.derived?.targetY, let measured = measurements?.boundaryY else {
            return nil
        }
        return (target, measured)
    }

    /// The Storage key inside the `scans` bucket (the row stores it with a `scans/` prefix).
    var storageKey: String {
        photoPath.hasPrefix("scans/") ? String(photoPath.dropFirst("scans/".count)) : photoPath
    }
}

/// `score-scan`'s `display` block. Mirrors what `ScanCopy` builds from a row.
nonisolated struct ScanDisplay: Codable, Hashable, Sendable {
    let tierLabel: String
    let message: String
    let offsetPercent: Int

    enum CodingKeys: String, CodingKey {
        case tierLabel = "tier_label"
        case message
        case offsetPercent = "offset_percent"
    }
}

/// A 200 or 502 body from `score-scan`.
nonisolated struct ScoreResponse: Decodable, Sendable {
    let scan: Scan
    let display: ScanDisplay?
    let cooldownUntil: Date?

    enum CodingKeys: String, CodingKey {
        case scan
        case display
        case cooldownUntil = "cooldown_until"
    }
}

/// A 429 body from `score-scan`.
nonisolated struct RateLimitResponse: Decodable, Sendable {
    let retryAfterSeconds: Int
    let reason: String

    enum CodingKeys: String, CodingKey {
        case retryAfterSeconds = "retry_after_seconds"
        case reason
    }
}

/// What the scanner shows before a photo is taken (`score-scan` preflight).
nonisolated struct ScanAllowance: Decodable, Hashable, Sendable {
    let cooldownUntil: Date?
    let attemptsLeft: Int
    /// The month's scoring budget is used up (phase 09): no scans until this time, the 1st of next month.
    var scoringPausedUntil: Date? = nil

    enum CodingKeys: String, CodingKey {
        case cooldownUntil = "cooldown_until"
        case attemptsLeft = "attempts_left"
        case scoringPausedUntil = "scoring_paused_until"
    }
}

/// Where the photo came from (phase 11). A library photo carries the capture date the phone read from it.
nonisolated enum PhotoOrigin: Hashable, Sendable {
    case camera
    case library(takenAt: Date)
}

/// The `score-scan` request body.
nonisolated struct ScoreRequest: Encodable, Hashable, Sendable {
    let clientScanId: UUID
    let photoPath: String
    let barId: UUID?
    let lat: Double?
    let lng: Double?
    let timezone: String
    var origin: PhotoOrigin = .camera

    enum CodingKeys: String, CodingKey {
        case clientScanId = "client_scan_id"
        case photoPath = "photo_path"
        case barId = "bar_id"
        case lat
        case lng
        case timezone
        case source
        case takenAt = "taken_at"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(clientScanId.uuidString.lowercased(), forKey: .clientScanId)
        try container.encode(photoPath, forKey: .photoPath)
        // Explicit nulls: the function treats a missing key and null the same, but this keeps the body obvious.
        try container.encode(barId?.uuidString.lowercased(), forKey: .barId)
        try container.encode(lat, forKey: .lat)
        try container.encode(lng, forKey: .lng)
        try container.encode(timezone, forKey: .timezone)
        switch origin {
        case .camera:
            try container.encode("camera", forKey: .source)
        case .library(let takenAt):
            try container.encode("library", forKey: .source)
            try container.encode(takenAt.ISO8601Format(), forKey: .takenAt)
        }
    }
}

extension Scan {
    static func sample(
        status: ScanStatus = .scored,
        score: Int? = 92,
        tier: Tier? = .excellent,
        direction: SplitDirection? = .above,
        offsetRatio: Double? = -0.09,
        mode: ScanMode? = .branded,
        atBar: Bool = true,
        rejectReason: RejectReason? = nil,
        createdAt: Date = .now
    ) -> Scan {
        let m = SamplePintImage.measurements
        let id = UUID()
        return Scan(
            id: id,
            clientScanId: id,
            userId: Profile.sample.id,
            barId: atBar ? Bar.samples[0].id : nil,
            photoPath: "scans/\(Profile.sample.id.uuidString.lowercased())/\(id.uuidString.lowercased()).jpg",
            lat: 52.3699,
            lng: 4.8971,
            distanceToBarM: atBar ? 12 : nil,
            atBar: atBar,
            timezone: "Europe/Amsterdam",
            nightKey: "2026-10-22",
            status: status,
            rejectReason: rejectReason,
            mode: status == .scored ? mode : nil,
            measurements: status == .failed ? nil : ScanMeasurements(
                isStoutPint: true, glassFullyVisible: true, gLogoVisible: mode == .branded,
                gTopY: m.gTopY, gBottomY: m.gBottomY, glassRimY: m.glassRimY, glassBaseY: m.glassBaseY,
                boundaryY: m.boundaryY, confidence: 0.86, issues: [],
                derived: status == .scored ? .init(targetY: SamplePintImage.targetY, gH: 0.2) : nil
            ),
            offsetRatio: status == .scored ? offsetRatio : nil,
            direction: status == .scored ? direction : nil,
            score: status == .scored ? score : nil,
            tier: status == .scored ? tier : nil,
            model: "claude-sonnet-5-5",
            createdAt: createdAt,
            bar: atBar ? BarName(name: Bar.samples[0].name) : nil
        )
    }

    static let perfectSample = Scan.sample(score: 100, tier: .perfect, direction: .on, offsetRatio: 0.02)
    static let rejectedSample = Scan.sample(status: .rejected, rejectReason: .gNotFound)
    static let historySamples: [Scan] = [
        .perfectSample,
        .sample(createdAt: .now.addingTimeInterval(-3_600)),
        .sample(score: 71, tier: .good, direction: .below, offsetRatio: 0.3, createdAt: .now.addingTimeInterval(-86_400)),
        .sample(score: 48, tier: .decent, direction: .below, offsetRatio: 0.46, mode: .unbranded, createdAt: .now.addingTimeInterval(-86_400 * 3)),
        .sample(score: 22, tier: .miss, direction: .above, offsetRatio: -0.62, atBar: false, createdAt: .now.addingTimeInterval(-86_400 * 6)),
    ]
}
