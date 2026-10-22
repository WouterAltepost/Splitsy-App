import Foundation

/// Client-side checks that mirror the database rules, so mistakes show inline before a round trip.
/// The database stays the authority: these only decide what to send and which message to show.
nonisolated enum Validation {
    // MARK: Email

    /// Trims and lowercases what the user typed.
    static func normalizedEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// A deliberately loose check: one @, something before it, and a dotted domain after it.
    /// The auth server does the real validation.
    static func isValidEmail(_ email: String) -> Bool {
        email.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]{2,}/) != nil
    }

    // MARK: Username

    enum UsernameProblem: Equatable {
        case tooShort, tooLong, invalidCharacters
    }

    static let usernameLength = 3...20

    /// Lowercases and trims, so "Wouter " becomes "wouter". Doesn't strip other characters;
    /// the user should see why a name is rejected rather than have it silently changed.
    static func normalizedUsername(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// `nil` when the (normalized) username fits `^[a-z0-9_]{3,20}$`.
    static func usernameProblem(_ username: String) -> UsernameProblem? {
        if username.wholeMatch(of: /[a-z0-9_]*/) == nil { return .invalidCharacters }
        if username.count < usernameLength.lowerBound { return .tooShort }
        if username.count > usernameLength.upperBound { return .tooLong }
        return nil
    }

    // MARK: Display name

    static let displayNameLength = 1...40

    static func normalizedDisplayName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isValidDisplayName(_ name: String) -> Bool {
        displayNameLength.contains(normalizedDisplayName(name).count)
    }

    // MARK: Age

    static let minimumAge = 18

    /// True from the 18th birthday onwards, in the given calendar.
    static func isAdult(birthDate: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        let years = calendar.dateComponents([.year], from: calendar.startOfDay(for: birthDate), to: now).year ?? 0
        return years >= minimumAge
    }

    // MARK: Invite code

    static let inviteCodeAlphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static let inviteCodeLength = 6

    /// Uppercases and drops whitespace. Returns `nil` unless the result is a well-formed code.
    static func normalizedInviteCode(_ raw: String) -> String? {
        let code = String(raw.uppercased().filter { !$0.isWhitespace })
        guard code.count == inviteCodeLength, code.allSatisfy(inviteCodeAlphabet.contains) else { return nil }
        return code
    }
}
