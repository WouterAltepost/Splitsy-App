import Foundation

/// The public pages (GitHub Pages, repo WouterAltepost/splitsy) and the terms version users accept.
nonisolated enum Legal {
    static let privacyURL = URL(string: "https://wouteraltepost.github.io/splitsy/privacy.html")!
    static let termsURL = URL(string: "https://wouteraltepost.github.io/splitsy/terms.html")!
    static let supportURL = URL(string: "https://wouteraltepost.github.io/splitsy/support.html")!
    static let supportEmail = "wjaltepost@gmail.com"

    /// Raise when the terms change in a way users must accept again: everyone below it sees the terms screen.
    static let termsVersion = 1
}
