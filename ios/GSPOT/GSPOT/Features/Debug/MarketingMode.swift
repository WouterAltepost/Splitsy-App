import Foundation

/// Fictional names for marketing screenshots (Instagram, store), so mock data never shows real people or real pubs.
///
///     xcrun simctl launch booted com.altepost.GSPOT.dev -GSPOTScreen profile -GSPOTMarketing YES
///
/// DEBUG only: in Release `isOn` is always false, so `pick` always returns the normal mock value.
nonisolated enum MarketingMode {
    static let isOn: Bool = {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "GSPOTMarketing")
        #else
        false
        #endif
    }()

    /// `normal` usually, `marketing` when the DEBUG launch flag is set.
    static func pick<T>(_ normal: T, marketing: T) -> T {
        isOn ? marketing : normal
    }
}
