import SwiftUI

// Color tokens from docs/DESIGN.md. This is the only file that contains hex values.
// Declared on ShapeStyle so both `Color.foam` and `.foregroundStyle(.foam)` work.
nonisolated extension ShapeStyle where Self == Color {
    /// App background.
    static var stout: Color { Color(hex: 0x0E0C0A) }
    /// Cards and list rows.
    static var surface: Color { Color(hex: 0x1A1714) }
    /// Sheets, elevated cards and input fields.
    static var surfaceRaised: Color { Color(hex: 0x24201C) }
    /// 1 pt borders and dividers.
    static var hairline: Color { Color.white.opacity(0.08) }
    /// Primary text and the primary button fill.
    static var foam: Color { Color(hex: 0xF3E9D7) }
    /// Secondary text and icons.
    static var foamMuted: Color { Color(hex: 0xA89F92) }
    /// Tertiary text and disabled states. Below AA for body text; don't use it for anything that must be read.
    static var foamFaint: Color { Color(hex: 0x6E665C) }
    /// Achievement only: perfect split, winner, podium #1, target line.
    static var gold: Color { Color(hex: 0xC9A24B) }
    /// Highlights in gold gradients and shimmer.
    static var goldGlow: Color { Color(hex: 0xE8C877) }
    /// Destructive actions and errors.
    static var ruby: Color { Color(hex: 0xC8553D) }
    /// "Going" RSVPs and success states.
    static var moss: Color { Color(hex: 0x7FA06A) }
    /// Scanner only: the corner brackets that frame the pint while it's analysed.
    static var scanFrame: Color { Color(hex: 0x5FBF76) }
    /// Scanner only: the line that sweeps through the pint while it's analysed.
    static var scanLine: Color { Color(hex: 0xB6F2A4) }
}

/// The drawn pint (`PintMark`, the loading pour, the app icon script mirrors these).
nonisolated enum PintColor {
    /// Top of the cream head.
    static let headTop = Color(hex: 0xFBF5E8)
    static let head = Color(hex: 0xF1E6CF)
    /// Bottom of the head, just above the stout.
    static let headShade = Color(hex: 0xD8C39C)
    /// The darker collar where the head meets the stout.
    static let headCollar = Color(hex: 0xC9AE84)
    /// Stout where the glass is thin: edges and base glow ruby.
    static let ruby = Color(hex: 0x5A1E12)
    static let rubyDeep = Color(hex: 0x1A0907)
    /// Stout in the middle of the glass.
    static let stout = Color(hex: 0x080403)
    /// The tan surge right after pouring, before the stout settles.
    static let surgeLight = Color(hex: 0xA88462)
    static let surgeDark = Color(hex: 0x5C3F2C)
}

nonisolated extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Score tiers. The server decides the tier; the app only maps it to copy and color.
nonisolated enum Tier: String, Codable, CaseIterable, Sendable {
    case perfect, excellent, good, decent, miss

    var label: String {
        switch self {
        case .perfect: "Perfect split"
        case .excellent: "So close"
        case .good: "Solid"
        case .decent: "Not bad"
        case .miss: "Missed the G"
        }
    }

    /// What VoiceOver reads for a score: "Score 87, So close".
    func spokenScore(_ score: Int) -> String {
        "Score \(score), \(label)"
    }

    var color: Color {
        switch self {
        case .perfect: .gold
        case .excellent: .foam
        case .good: Color(hex: 0xD6C7A8)
        case .decent: .foamMuted
        case .miss: .foamFaint
        }
    }
}

/// The 8 avatar presets. The raw value is what's stored in `profiles.avatar_color`:
/// uppercase `#RRGGBB`, as the database check requires.
nonisolated enum AvatarColor: String, Codable, CaseIterable, Sendable {
    case clay = "#B5654A"
    case gold = "#C9A24B"
    case moss = "#7FA06A"
    case teal = "#5F8A8B"
    case indigo = "#6C7BB5"
    case violet = "#9A6FB0"
    case rose = "#B56A86"
    case taupe = "#8C7B6B"

    /// A readable name for VoiceOver.
    var accessibilityName: String {
        switch self {
        case .clay: "Clay"
        case .gold: "Gold"
        case .moss: "Moss"
        case .teal: "Teal"
        case .indigo: "Indigo"
        case .violet: "Violet"
        case .rose: "Rose"
        case .taupe: "Taupe"
        }
    }

    var color: Color {
        Color(hex: UInt32(rawValue.dropFirst(), radix: 16) ?? 0)
    }

    /// A color outside the presets (say, a palette change later) decodes as taupe instead of failing the row.
    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AvatarColor(rawValue: raw.uppercased()) ?? .taupe
    }
}
