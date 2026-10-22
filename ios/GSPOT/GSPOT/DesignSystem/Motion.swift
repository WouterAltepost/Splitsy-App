import SwiftUI

/// Motion tokens from docs/DESIGN.md. Every animation explains a change; nothing moves for decoration.
enum Motion {
    /// Taps, toggles, chip changes.
    static let quick = Animation.snappy(duration: 0.25)
    /// Navigation-level changes, sheet content, list updates.
    static let standard = Animation.smooth(duration: 0.35)
    /// Rewards: tier badge, podium, winner crown.
    static let playful = Animation.bouncy(duration: 0.5)
    /// What every animation becomes under Reduce Motion.
    static let fade = Animation.easeInOut(duration: 0.2)

    /// Swaps movement for a plain fade when Reduce Motion is on.
    static func respecting(_ reduceMotion: Bool, _ animation: Animation) -> Animation {
        reduceMotion ? fade : animation
    }

    /// Swaps a moving transition for opacity when Reduce Motion is on.
    static func transition(_ reduceMotion: Bool, _ transition: AnyTransition) -> AnyTransition {
        reduceMotion ? .opacity : transition
    }
}
