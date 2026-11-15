import SwiftUI

/// Whose profile the shared cards (stats, charts, bars, badges, splits) are showing (feedback round 5): your own,
/// or someone you follow or share a crew with. Only the wording changes.
enum ProfileSubject: Equatable {
    case me
    /// Their first name.
    case person(String)

    /// "Your" or "Sam's", to start a sentence.
    var possessive: String {
        switch self {
        case .me: "Your"
        case .person(let name): "\(name)'s"
        }
    }

    /// "your" or "Sam's", mid-sentence.
    var possessiveLower: String {
        switch self {
        case .me: "your"
        case .person(let name): "\(name)'s"
        }
    }

    var isMe: Bool { self == .me }
}

extension EnvironmentValues {
    @Entry var profileSubject: ProfileSubject = .me
}
