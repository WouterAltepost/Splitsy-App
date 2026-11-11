import Foundation

/// What `request_bar_cells` says about the map cells in view (phase 08). The server imports a cell's bars
/// from OpenStreetMap the first time anyone looks at it; until then the cell is pending.
nonisolated struct BarCellSummary: Codable, Equatable, Sendable {
    /// Cells in view (also when the view is too wide to import).
    let cells: Int
    /// Being looked up right now: "Looking for stout bars here…".
    let pending: Int
    let done: Int
    /// The lookup failed (OpenStreetMap busy); the server tries again later.
    let failed: Int
    /// Outside the region where bars are found automatically (Europe for now).
    let outside: Int
    /// Skipped because a daily limit was reached.
    let limited: Int
    /// The view spans too many cells; nothing is imported until the user zooms in.
    let tooWide: Bool

    enum CodingKeys: String, CodingKey {
        case cells
        case pending
        case done
        case failed
        case outside
        case limited
        case tooWide = "too_wide"
    }

    init(cells: Int, pending: Int = 0, done: Int = 0, failed: Int = 0, outside: Int = 0, limited: Int = 0, tooWide: Bool = false) {
        self.cells = cells
        self.pending = pending
        self.done = done
        self.failed = failed
        self.outside = outside
        self.limited = limited
        self.tooWide = tooWide
    }

    /// Every cell in view is outside the region.
    var isOutsideRegion: Bool { !tooWide && cells > 0 && outside == cells }
}
