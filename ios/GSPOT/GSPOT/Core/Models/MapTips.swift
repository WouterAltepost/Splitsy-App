import Foundation

/// A decided bar tip (feedback round 6): a suggested bar or a "doesn't serve stout" report, confirmed or not.
/// Shown to its author once (`my_map_tip_notices`).
nonisolated struct MapTipNotice: Decodable, Hashable, Identifiable, Sendable {
    enum Kind: String, Decodable, Sendable { case suggestion, report }
    enum Outcome: String, Decodable, Sendable { case confirmed, rejected }

    let id: UUID
    let kind: Kind
    let barName: String
    let outcome: Outcome
    let decidedAt: Date
    /// Rejected tips within 90 days up to this one.
    let strikes: Int
    /// Set while 3 strikes pause suggesting and reporting.
    let lockedUntil: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case barName = "bar_name"
        case outcome
        case decidedAt = "decided_at"
        case strikes
        case lockedUntil = "locked_until"
    }

    /// Strikes that pause bar tips for 30 days, within 90 days.
    static let strikeLimit = 3

    var title: String {
        switch (kind, outcome) {
        case (.suggestion, .confirmed): "\(barName) is on the map"
        case (.report, .confirmed): "\(barName) is off the map"
        case (.suggestion, .rejected): "\(barName) wasn't added"
        case (.report, .rejected): "\(barName) stays on the map"
        }
    }

    var message: String {
        switch outcome {
        case .confirmed:
            return kind == .suggestion
                ? "We checked it: it pours stout. Thanks for finding it. It counts towards your Scout badges, and your splits there count now."
                : "We checked it and you were right: it doesn't pour stout. Thanks for keeping the map honest. It counts towards your Scout badges."
        case .rejected:
            let what = kind == .suggestion ? "it doesn't look like a bar that pours stout" : "it does pour stout"
            if let lockedUntil {
                return "We checked it, and \(what). That's \(strikes) tips that weren't right in 90 days, so suggesting and reporting bars is paused until \(lockedUntil.formatted(date: .abbreviated, time: .omitted)). Repeated false tips can lead to your account being removed."
            }
            return "We checked it, and \(what). That's \(strikes) of \(Self.strikeLimit): after \(Self.strikeLimit) tips that aren't right within 90 days, suggesting and reporting bars pauses for 30 days, and repeated false tips can lead to your account being removed."
        }
    }
}

/// `map_tip_summary`: confirmed tips, and on your own profile your strikes.
nonisolated struct MapTipSummary: Decodable, Equatable, Sendable {
    let confirmed: Int
    let strikes: Int
    let lockedUntil: Date?

    enum CodingKeys: String, CodingKey {
        case confirmed
        case strikes
        case lockedUntil = "locked_until"
    }
}

extension MapTipNotice {
    static let samples: [MapTipNotice] = [
        MapTipNotice(id: UUID(), kind: .suggestion, barName: "The Corner House", outcome: .confirmed,
                     decidedAt: .now.addingTimeInterval(-3_600), strikes: 0, lockedUntil: nil),
        MapTipNotice(id: UUID(), kind: .report, barName: "O'Reilly's", outcome: .rejected,
                     decidedAt: .now.addingTimeInterval(-600), strikes: 1, lockedUntil: nil),
    ]
}
