import SwiftUI

@Observable @MainActor
final class MemberScansModel {
    enum State: Equatable {
        case loading
        case loaded([Scan])
        case failed(String)
    }

    private(set) var state: State = .loading
    let competition: Competition
    let standing: Standing
    let scans: any ScanService
    private let service: any CompetitionService

    init(competition: Competition, standing: Standing, service: any CompetitionService, scans: any ScanService) {
        self.competition = competition
        self.standing = standing
        self.service = service
        self.scans = scans
    }

    func load() async {
        do {
            state = .loaded(try await service.countedScans(competition: competition, userId: standing.userId))
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load these splits.")
        }
    }

    /// The best scan of each night: the ones the points are built from (up to `top_n` of them).
    func isNightlyBest(_ scan: Scan, in scans: [Scan]) -> Bool {
        let best = scans.filter { $0.nightKey == scan.nightKey }.max { ($0.score ?? 0, $1.createdAt) < ($1.score ?? 0, $0.createdAt) }
        return best?.id == scan.id
    }
}

/// The scans that counted for one member in one competition. Each opens the scan detail.
struct MemberScansView: View {
    let scanZoom: Namespace.ID

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: MemberScansModel

    init(competition: Competition, standing: Standing, scanZoom: Namespace.ID, environment: AppEnvironment) {
        self.scanZoom = scanZoom
        _model = State(initialValue: MemberScansModel(
            competition: competition, standing: standing, service: environment.competitions, scans: environment.scans
        ))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                summary
                content
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .screenBackground()
        .navigationTitle(CompetitionCopy.firstName(model.standing.displayName))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private var summary: some View {
        let standing = model.standing
        // At accessibility sizes the avatar sits above the text and the stats stack, so nothing gets squeezed.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        let statsLayout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return Card {
            layout {
                Avatar(name: standing.displayName, color: standing.avatarColor, photoPath: standing.avatarPath, size: .l, showsWinnerRing: standing.rank == 1 && standing.hasScored)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(standing.displayName)
                        .textStyle(.title)
                        .foregroundStyle(.foam)
                    Text("Place \(standing.rank) · \(CompetitionCopy.nights(standing, topN: model.competition.topN))")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                    statsLayout {
                        stat("Points", CompetitionCopy.points(standing.points), spoken: CompetitionCopy.pointsPhrase(standing.points))
                        stat("Best", standing.bestScore.map(String.init) ?? "–",
                             spoken: standing.bestScore.map { "Best score \($0)" } ?? "Best score, none yet")
                        stat("Perfect", "\(standing.perfectCount)")
                    }
                    .padding(.top, Spacing.xxs)
                }
            }
        }
    }

    /// `spoken` replaces the combined "value, label" VoiceOver reading where a bare number would be unclear.
    private func stat(_ label: String, _ value: String, spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .textStyle(.scoreSmall)
                .foregroundStyle(.foam)
            Text(label)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken.map { Text($0) } ?? Text("\(value), \(label)"))
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.s) {
                ForEach(0..<3, id: \.self) { _ in SkeletonBlock(height: 64, cornerRadius: Radius.chip) }
            }
        case .failed(let message):
            ErrorBanner(message: message) { Task { await model.load() } }
        case .loaded(let scans) where scans.isEmpty:
            EmptyState(
                systemImage: "camera.viewfinder",
                title: "Nothing counted yet",
                message: "Scored scans at a bar during the round show up here."
            )
            .padding(.top, Spacing.l)
        case .loaded(let scans):
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Splits that counted")
                    .textStyle(.title)
                    .foregroundStyle(.foam)
                ForEach(scans) { scan in
                    NavigationLink(value: CrewRoute.scan(scan)) {
                        row(scan, isBest: model.isNightlyBest(scan, in: scans))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ scan: Scan, isBest: Bool) -> some View {
        HStack(spacing: Spacing.s) {
            Color.surfaceRaised
                .frame(width: 56, height: 56)
                .overlay { RemoteScanPhoto(scan: scan, service: model.scans, contentMode: .fill) }
                .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .matchedTransitionSource(id: scan.id, in: scanZoom)
            VStack(alignment: .leading, spacing: 2) {
                Text(scan.bar?.name ?? "A bar")
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                Text(scan.createdAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                if isBest {
                    Text("Best of the night")
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                }
            }
            Spacer(minLength: 0)
            if let score = scan.score, let tier = scan.tier {
                ScoreBadge(score: score, tier: tier)
            }
        }
        .padding(Spacing.xs)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

#Preview {
    @Previewable @Namespace var zoom
    let environment = AppEnvironment.mockSignedIn()
    NavigationStack {
        MemberScansView(competition: .sample, standing: Standing.samples[0], scanZoom: zoom, environment: environment)
    }
    .previewEnvironment(environment)
    .preferredColorScheme(.dark)
}
