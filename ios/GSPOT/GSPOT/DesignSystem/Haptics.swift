import SwiftUI

/// Haptics per moment, from docs/DESIGN.md. Use with `.sensoryFeedback(Haptics.shutter, trigger: ...)`.
enum Haptics {
    static let buttonPress = SensoryFeedback.impact(weight: .light)
    static let shutter = SensoryFeedback.impact(weight: .medium)
    static let result = SensoryFeedback.success
    /// Fire twice in a row for a perfect score.
    static let perfect = SensoryFeedback.impact(weight: .heavy)
    static let rejection = SensoryFeedback.warning
    static let rsvp = SensoryFeedback.selection
    /// Selecting a pin on the map.
    static let pinSelect = SensoryFeedback.selection
    /// A bar was added to the map (or found already there).
    static let barAdded = SensoryFeedback.success
    static let error = SensoryFeedback.error
    /// Something was created or joined: a crew, a competition, a plan, a saved profile.
    static let success = SensoryFeedback.success
    /// Picking one option from a set: a colour, an emoji, a rating.
    static let selection = SensoryFeedback.selection
}
