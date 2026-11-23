import Foundation

/// Small bits of state that live on this device only. Never holds a date of birth or anything secret;
/// the Supabase SDK keeps the session in the keychain itself.
final class LocalStore {
    private let defaults: UserDefaults
    /// Set for ephemeral stores, whose suite is deleted again when the store goes away.
    private let ephemeralSuiteName: String?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.ephemeralSuiteName = nil
    }

    private init(ephemeralSuiteName name: String) {
        self.defaults = UserDefaults(suiteName: name)!
        self.ephemeralSuiteName = name
    }

    isolated deinit {
        if let ephemeralSuiteName {
            defaults.removePersistentDomain(forName: ephemeralSuiteName)
        }
    }

    /// A store backed by a throwaway suite, for previews and tests.
    static func ephemeral() -> LocalStore {
        LocalStore(ephemeralSuiteName: "GSPOT.ephemeral.\(UUID().uuidString)")
    }

    private enum Key {
        static let cachedProfile = "gspot.cachedProfile"
        static let ageConfirmedAt = "gspot.ageConfirmedAt"
        static let isAgeBlocked = "gspot.isAgeBlocked"
        static let pendingInviteCode = "gspot.pendingInviteCode"
        static let hasSeenCameraPrimer = "gspot.hasSeenCameraPrimer"
        static let seenCelebrations = "gspot.seenCelebrations"
        static let seenBadges = "gspot.seenBadges"
        static let hasSeenReminderPrimer = "gspot.hasSeenReminderPrimer"
        static let lastSignInEmail = "gspot.lastSignInEmail"
        static let appleDisplayName = "gspot.appleDisplayName"
        static let hasSeenScanGuideTip = "gspot.hasSeenScanGuideTip"
        static let minimumAppVersion = "gspot.minimumAppVersion"
        static let scanCooldownUntil = "gspot.scanCooldownUntil"
    }

    /// When the 20-minute pause after the last scored split ends (feedback round 7), so a new scanner shows the
    /// countdown the moment it opens, also after a relaunch or offline. The server stays the real check.
    var scanCooldownUntil: Date? {
        get { defaults.object(forKey: Key.scanCooldownUntil) as? Date }
        set { defaults.set(newValue, forKey: Key.scanCooldownUntil) }
    }

    /// The last minimum app version the server gave (forced updates, 21 Nov 2026), so an outdated build stays
    /// blocked when it opens offline. Belongs to the device: sign out keeps it.
    var minimumAppVersion: String? {
        get { defaults.string(forKey: Key.minimumAppVersion) }
        set { defaults.set(newValue, forKey: Key.minimumAppVersion) }
    }

    /// Set once the "put the G in the box" tip has been shown (phase 11), so it appears before the first scan only.
    var hasSeenScanGuideTip: Bool {
        get { defaults.bool(forKey: Key.hasSeenScanGuideTip) }
        set { defaults.set(newValue, forKey: Key.hasSeenScanGuideTip) }
    }

    /// The name Apple gave on the first Sign in with Apple (it's only sent once), to prefill profile setup.
    var appleDisplayName: String? {
        get { defaults.string(forKey: Key.appleDisplayName) }
        set { defaults.set(newValue, forKey: Key.appleDisplayName) }
    }

    /// The email of the last account that signed in on this phone. Kept on sign out, so the app opens on
    /// "Welcome back" (log in) instead of the first-time onboarding; cleared when the account is deleted.
    var lastSignInEmail: String? {
        get { defaults.string(forKey: Key.lastSignInEmail) }
        set { defaults.set(newValue, forKey: Key.lastSignInEmail) }
    }

    /// The signed-in user's last known profile, so a returning user lands in the app without waiting.
    var cachedProfile: Profile? {
        get { defaults.data(forKey: Key.cachedProfile).flatMap { try? decoder.decode(Profile.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? encoder.encode($0) }, forKey: Key.cachedProfile) }
    }

    /// When the user passed the age gate on this device. Written to `profiles.age_confirmed_at` at profile creation.
    var ageConfirmedAt: Date? {
        get { defaults.object(forKey: Key.ageConfirmedAt) as? Date }
        set { defaults.set(newValue, forKey: Key.ageConfirmedAt) }
    }

    /// Set when someone picked an under-18 date. Keeps the gate closed across relaunches.
    var isAgeBlocked: Bool {
        get { defaults.bool(forKey: Key.isAgeBlocked) }
        set { defaults.set(newValue, forKey: Key.isAgeBlocked) }
    }

    /// An invite code from a `splitsy://join/<code>` link, kept until it is joined or dismissed.
    var pendingInviteCode: String? {
        get { defaults.string(forKey: Key.pendingInviteCode) }
        set { defaults.set(newValue, forKey: Key.pendingInviteCode) }
    }

    /// Set once the camera primer has been shown, so it appears on the first scan only.
    var hasSeenCameraPrimer: Bool {
        get { defaults.bool(forKey: Key.hasSeenCameraPrimer) }
        set { defaults.set(newValue, forKey: Key.hasSeenCameraPrimer) }
    }

    /// Set once the reminder primer has been shown, so it appears before the first Going only.
    /// Belongs to the device (notification permission is per app), so sign out keeps it.
    var hasSeenReminderPrimer: Bool {
        get { defaults.bool(forKey: Key.hasSeenReminderPrimer) }
        set { defaults.set(newValue, forKey: Key.hasSeenReminderPrimer) }
    }

    /// Competitions whose winner celebration this device has shown, so it plays once per competition.
    func hasSeenCelebration(for competitionId: UUID) -> Bool {
        seenCelebrations.contains(competitionId.uuidString)
    }

    func markCelebrationSeen(for competitionId: UUID) {
        defaults.set(Array(seenCelebrations.union([competitionId.uuidString])), forKey: Key.seenCelebrations)
    }

    /// Badges whose unlock moment was shown on this device (raw `BadgeKind` values).
    var seenBadges: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.seenBadges) ?? []) }
        set { defaults.set(Array(newValue), forKey: Key.seenBadges) }
    }

    private var seenCelebrations: Set<String> {
        Set(defaults.stringArray(forKey: Key.seenCelebrations) ?? [])
    }

    /// Clears everything tied to the signed-in account. The age gate result and the block stay:
    /// they belong to the device's owner, not the account.
    func clearAccountData() {
        cachedProfile = nil
        pendingInviteCode = nil
        scanCooldownUntil = nil
        defaults.removeObject(forKey: Key.seenCelebrations)
        defaults.removeObject(forKey: Key.seenBadges)
    }
}
