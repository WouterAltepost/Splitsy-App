import Foundation

/// Links the app understands, via the custom `gspot` URL scheme.
nonisolated enum DeepLink: Equatable {
    /// `gspot://join/XK7P2Q`
    case join(code: String)

    init?(url: URL) {
        guard url.scheme?.lowercased() == "gspot" else { return nil }
        // `gspot://join/CODE` puts "join" in the host; also accept `gspot:/join/CODE` and `gspot:join/CODE`.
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
