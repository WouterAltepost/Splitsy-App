import Foundation

/// The map's copy of every bar, kept between launches so the pins (and the city clusters when zoomed out)
/// show the moment the map opens. The map refreshes it from the server in the background on every visit.
/// Public data only, so it isn't cleared on sign-out.
nonisolated enum BarCache {
    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "bars-v1.json")
    }

    /// Empty when there's no copy yet or it can't be read (the server load then fills the map).
    static func load() -> [Bar] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Bar].self, from: data)) ?? []
    }

    static func save(_ bars: [Bar]) {
        guard let data = try? JSONEncoder().encode(bars) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
