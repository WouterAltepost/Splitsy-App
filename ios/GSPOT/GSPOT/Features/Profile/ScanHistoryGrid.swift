import SwiftUI

@Observable @MainActor
final class ScanHistoryModel {
    enum State: Equatable {
        case loading
        case loaded([Scan])
        case failed(String)
    }

    private(set) var state: State = .loading
    let service: any ScanService
    private let userId: UUID

    init(service: any ScanService, userId: UUID) {
        self.service = service
        self.userId = userId
    }

    /// Keeps what's on screen while refreshing, so returning to the tab doesn't flash a skeleton.
    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await service.myScans(userId: userId))
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load your splits.")
        }
    }
}

/// Your scored scans, newest first. Tapping one zooms into the scan detail.
struct ScanHistoryGrid: View {
    @Environment(\.profileSubject) private var subject
    let model: ScanHistoryModel
    let namespace: Namespace.ID

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Two columns at accessibility text sizes, so the score badge still fits on the thumbnail.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.xxs), count: dynamicTypeSize.isAccessibilitySize ? 2 : 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("\(subject.possessive) splits")
                .textStyle(.title)
                .foregroundStyle(.foam)
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            LazyVGrid(columns: columns, spacing: Spacing.xxs) {
                ForEach(0..<6, id: \.self) { _ in
                    Color.surfaceRaised
                        .aspectRatio(1, contentMode: .fit)
                        .shimmer(tint: .foam, intensity: 0.08, period: 1.6)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Loading \(subject.possessiveLower) splits")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
        case .loaded(let scans) where scans.isEmpty:
            Card {
                HStack(alignment: .top, spacing: Spacing.s) {
                    Image(systemName: "camera.viewfinder")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.foamMuted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("No splits yet")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text(subject.isMe ? "Your scored scans show up here, newest first." : "Their scored scans show up here, newest first.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                    Spacer(minLength: 0)
                }
            }
        case .loaded(let scans):
            LazyVGrid(columns: columns, spacing: Spacing.xxs) {
                ForEach(scans) { scan in
                    NavigationLink(value: scan) {
                        ScanThumbnail(scan: scan, service: model.service)
                            .matchedTransitionSource(id: scan.id, in: namespace)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct ScanThumbnail: View {
    let scan: Scan
    let service: any ScanService

    var body: some View {
        Color.surfaceRaised
            .aspectRatio(1, contentMode: .fit)
            .overlay { RemoteScanPhoto(scan: scan, service: service, contentMode: .fill) }
            .overlay(alignment: .bottomLeading) {
                if let score = scan.score, let tier = scan.tier {
                    ScoreBadge(score: score, tier: tier)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .scaleEffect(0.8, anchor: .bottomLeading)
                        .padding(Spacing.xxs)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        let score: String
        if let value = scan.score, let tier = scan.tier {
            score = tier.spokenScore(value)
        } else {
            score = scan.score.map { "Score \($0)" } ?? "Not scored"
        }
        let place = scan.bar?.name ?? "not at a bar"
        return "\(score), \(place), \(scan.createdAt.formatted(date: .abbreviated, time: .shortened))"
    }
}

#Preview {
    @Previewable @Namespace var namespace
    @Previewable @State var model = ScanHistoryModel(service: MockScanService(), userId: Profile.sample.id)
    ScrollView {
        ScanHistoryGrid(model: model, namespace: namespace)
            .padding(Spacing.screen)
    }
    .task { await model.load() }
    .screenBackground()
    .preferredColorScheme(.dark)
}
