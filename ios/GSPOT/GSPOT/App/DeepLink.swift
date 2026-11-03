import Foundation

/// Links the app understands, via the custom `splitsy` URL scheme. `gspot` links, shared before the app
/// was renamed, keep working.
nonisolated enum DeepLink: Equatable {
    /// `splitsy://join/XK7P2Q`
    case join(code: String)

    static let schemes: Set<String> = ["splitsy", "gspot"]

    init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), Self.schemes.contains(scheme) else { return nil }
        // `splitsy://join/CODE` puts "join" in the host; also accept `splitsy:/join/CODE` and `splitsy:join/CODE`.
        var parts = url.pathComponents.filter { $0 != "/" }
        if let host = url.host(), !host.isEmpty {
            parts.insert(host, at: 0)
        } else if parts.isEmpty, let opaque = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path {
            parts = opaque.split(separator: "/").map(String.init)
        }

        guard parts.count == 2, parts[0].lowercased() == "join",
              let code = Validation.normalizedInviteCode(parts[1].removingPercentEncoding ?? parts[1])
        else { return nil }
        self = .join(code: code)
    }
}
