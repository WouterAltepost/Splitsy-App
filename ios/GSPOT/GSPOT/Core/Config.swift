import Foundation

/// Values injected at build time: `Config/Secrets.xcconfig` → build settings → `Info.plist` → here.
/// A missing or malformed value stops the app at launch with a message that says how to fix it.
enum Config {
    static let supabaseURL: URL = {
        let raw = string(for: "SupabaseURL")
        guard let url = URL(string: raw), url.scheme == "https", url.host() != nil else {
            fail("SupabaseURL '\(raw)' is not a valid https URL. In Secrets.xcconfig, write it as https:/$()/<ref>.supabase.co.")
        }
        return url
    }()

    static let supabaseAnonKey: String = string(for: "SupabaseAnonKey")

    private static func string(for key: String) -> String {
        let value = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !value.isEmpty, !value.hasPrefix("$(") else {
            fail("\(key) is missing. Copy ios/GSPOT/GSPOT/Config/Secrets.example.xcconfig to Secrets.xcconfig and fill in your Supabase values.")
        }
        return value
    }

    private static func fail(_ message: String) -> Never {
        #if DEBUG
        fatalError("[Config] \(message)")
        #else
        preconditionFailure("[Config] \(message)")
        #endif
    }
}
