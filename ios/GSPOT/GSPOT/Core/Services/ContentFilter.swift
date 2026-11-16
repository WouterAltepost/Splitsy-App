import Foundation
import Observation

/// What this user reported or blocked, applied on this phone right away (phase 09). The server hides reported
/// splits and plans too; this also covers what's already on screen, and reported photos (profile and crew),
/// which the server can't take away from someone who still sees the person or the crew.
@Observable @MainActor
final class ContentFilter {
    private(set) var hiddenScanIds: Set<UUID> = []
    private(set) var hiddenPlanIds: Set<UUID> = []
    private(set) var hiddenPhotoPaths: Set<String> = []

    /// Loads the user's hides; call when the app opens. A failure keeps what's known.
    func load(from moderation: any ModerationService) async {
        guard let hides = try? await moderation.hiddenContent() else { return }
        hiddenScanIds = Set(hides.filter { $0.kind == .scan }.map(\.targetId))
        hiddenPlanIds = Set(hides.filter { $0.kind == .plan }.map(\.targetId))
        hiddenPhotoPaths = Set(hides.compactMap(\.photoPath))
    }

    /// Right after a report.
    func hide(_ kind: ReportKind, targetId: UUID, photoPath: String?) {
        switch kind {
        case .scan: hiddenScanIds.insert(targetId)
        case .plan: hiddenPlanIds.insert(targetId)
        case .avatar, .crew, .profile: break
        }
        if let photoPath, kind != .scan { hiddenPhotoPaths.insert(photoPath) }
    }

    /// A reported profile or crew photo: show the initials or emoji instead.
    func hidesPhoto(_ path: String?) -> Bool {
        path.map(hiddenPhotoPaths.contains) ?? false
    }

    func reset() {
        hiddenScanIds = []
        hiddenPlanIds = []
        hiddenPhotoPaths = []
    }
}
