import Foundation
import Observation

/// Forced updates (Wouter, 21 Nov 2026): when this build is older than the minimum founders set in the portal,
/// the app is covered by `UpdateRequiredView`, which can't be dismissed. Checked when the app opens and every time
/// it comes back to the foreground. The last minimum is kept on the phone, so an old build stays blocked offline;
/// a failed check never unblocks or blocks by itself.
@Observable @MainActor
final class UpdateGate {
    private(set) var minimum: AppVersion?
    let current: AppVersion?

    private let service: any AppVersionService
    private let store: LocalStore
    private var lastCheck: Date?
    private var isChecking = false

    init(service: any AppVersionService, store: LocalStore, current: AppVersion? = .current) {
        self.service = service
        self.store = store
        self.current = current
        self.minimum = store.minimumAppVersion.flatMap(AppVersion.init)
    }

    var isUpdateRequired: Bool {
        guard let current, let minimum else { return false }
        return current < minimum
    }

    /// `force` skips the one-minute pause between checks (used at launch).
    func check(force: Bool = false) async {
        if isChecking { return }
        if !force, let lastCheck, Date.now.timeIntervalSince(lastCheck) < 60 { return }
        isChecking = true
        defer { isChecking = false }
        guard let fresh = try? await service.minimumVersion() else { return }
        lastCheck = .now
        minimum = fresh
        store.minimumAppVersion = fresh.description
    }
}
