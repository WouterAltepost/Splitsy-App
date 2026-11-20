import Foundation

/// The public pages (GitHub Pages, repo WouterAltepost/splitsy) and the terms version users accept.
nonisolated enum Legal {
    static let privacyURL = URL(string: "https://wouteraltepost.github.io/splitsy/privacy.html")!
    static let termsURL = URL(string: "https://wouteraltepost.github.io/splitsy/terms.html")!
    static let supportURL = URL(string: "https://wouteraltepost.github.io/splitsy/support.html")!
    static let supportEmail = "wjaltepost@gmail.com"
    /// The App Store page (app id from App Store Connect).
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6833879431")!

    /// The crew invite page (phase 11): works without the app. It shows the code, tries `splitsy://join/<code>`
    /// and links to the App Store. A github.io project site can't host universal links (the association file must
    /// sit at the domain root), so the link opens the page, not the app; a custom domain would allow that later.
    static func joinPage(code: String) -> URL {
        var components = URLComponents(string: "https://wouteraltepost.github.io/splitsy/join/")!
        components.queryItems = [URLQueryItem(name: "code", value: code)]
        return components.url!
    }

    /// Raise when the terms change in a way users must accept again: everyone below it sees the terms screen.
    static let termsVersion = 1
}
