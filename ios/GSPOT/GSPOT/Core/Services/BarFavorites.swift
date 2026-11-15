import Foundation
import Observation

/// Your favourite bars (`bar_favorites`, private to you, synced with your account). One shared copy, so the
/// map's heart list, its filter and the heart on the bar sheet always agree. Changes show at once and roll
/// back if the server says no.
@Observable @MainActor
final class BarFavorites {
    private(set) var ids: Set<UUID> = []
    private(set) var hasLoaded = false
    /// Set when a change couldn't be saved; the screen showing it clears it.
    var errorMessage: String?

    private let bars: any BarService

    init(bars: any BarService) {
        self.bars = bars
    }

    func contains(_ barId: UUID) -> Bool { ids.contains(barId) }

    /// Keeps what's there when offline.
    func load() async {
        guard let loaded = try? await bars.favoriteBarIds() else { return }
        ids = loaded
        hasLoaded = true
    }

    func toggle(_ barId: UUID) async {
        let isFavorite = !ids.contains(barId)
        if isFavorite { ids.insert(barId) } else { ids.remove(barId) }
        do {
            try await bars.setFavorite(barId: barId, isFavorite)
        } catch {
            if isFavorite { ids.remove(barId) } else { ids.insert(barId) }
            errorMessage = error.errorDescription ?? "Couldn't save your favourite."
        }
    }

    /// Sign out: the next account starts empty.
    func reset() {
        ids = []
        hasLoaded = false
        errorMessage = nil
    }
}
