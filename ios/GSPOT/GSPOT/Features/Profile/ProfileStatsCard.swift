import SwiftUI

@Observable @MainActor
final class ProfileStatsModel {
    enum State: Equatable {
        case loading
        case loaded(ProfileStats)
        case failed(String)
    }

    private(set) var state: State = .loading
    private let profiles: any ProfileService
    private let userId: UUID

    init(profiles: any ProfileService, userId: UUID) {
        self.profiles = profiles
        self.userId = userId
    }

    /// Keeps the numbers on screen while refreshing, like the history grid.
    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await profiles.stats(userId: userId))
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load your stats.")
        }
    }
}

/// Average over all splits, personal best, perfect splits and bars (SPEC 4.7). About quality, never pint counts.
struct ProfileStatsCard: View {
    let model: ProfileStatsModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.xs, alignment: .top), count: count)
    }

    var body: some View {
        switch model.state {
        case .loading:
            LazyVGrid(columns: columns, spacing: Spacing.xs) {
                ForEach(0..<4, id: \.self) { _ in
                    StatTileFrame {
                        SkeletonBlock(width: 56, height: 28)
                        SkeletonBlock(width: 96, height: 12)
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Loading your stats")
        case .failed(let message):
            ErrorBanner(message: message) { Task { await model.load() } }
        case .loaded(let stats) where stats.scoredCount == 0:
            Card {
                HStack(alignment: .top, spacing: Spacing.s) {
                    Image(systemName: "chart.bar")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.foamMuted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("No stats yet")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text("Your personal best, perfect splits and recent average show up after your first split.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                    Spacer(minLength: 0)
                }
            }
            .accessibilityElement(children: .combine)
        case .loaded(let stats):
            VStack(spacing: Spacing.xs) {
                SkillLevelCard(stats: stats)
                grid(stats)
            }
            .animation(Motion.respecting(reduceMotion, Motion.standard), value: stats)
        }
    }

    private func grid(_ stats: ProfileStats) -> some View {
            LazyVGrid(columns: columns, spacing: Spacing.xs) {
                StatTile(
                    value: (stats.allTimeAverage ?? stats.recentAverage).map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–",
                    label: "Average",
                    isHighlighted: false
                )
                StatTile(
                    value: stats.bestScore.map { "\($0)" } ?? "–",
                    label: "Personal best",
                    isHighlighted: stats.bestScore == 100
                )
                StatTile(value: "\(stats.perfectCount)", label: "Perfect splits", isHighlighted: stats.perfectCount > 0)
                StatTile(value: "\(stats.barCount)", label: stats.barCount == 1 ? "Bar split at" : "Bars split at", isHighlighted: false)
            }
    }
}

/// The skill level the server gave, the six steps as a row of pips, and what the next level takes.
/// Based on the average of the last 10 splits, so it rewards steady pouring, not volume.
private struct SkillLevelCard: View {
    let stats: ProfileStats

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Skill level")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                            .textCase(.uppercase)
                        Text(stats.skillLevel?.title ?? "Not ranked yet")
                            .textStyle(.title)
                            .foregroundStyle(stats.skillLevel == .legend ? Color.gold : Color.foam)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: Spacing.xxs) {
                    ForEach(SkillLevel.allCases, id: \.self) { level in
                        Capsule()
                            .fill(pipColor(level))
                            .frame(height: 6)
                    }
                }
                .accessibilityHidden(true)
                Text(hint)
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func pipColor(_ level: SkillLevel) -> Color {
        guard let current = stats.skillLevel, level.rank <= current.rank else { return .surfaceRaised }
        return current == .legend ? .gold : .foam
    }

    private var hint: String {
        guard let level = stats.skillLevel else {
            let left = max(0, 3 - stats.scoredCount)
            return "Score \(left == 1 ? "1 more split" : "\(left) more splits") to get your level."
        }
        guard let next = level.next else { return "The top level. Keep the splits clean to stay here." }
        return "From the average of your last 10 splits. Reach \(next.minimumAverage) for \(next.title)."
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    /// Gold for achievements: a perfect personal best, or any perfect splits.
    let isHighlighted: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StatTileFrame {
            Text(value)
                .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(isHighlighted ? Color.gold : Color.foam)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .textCase(.uppercase)
        }
        .accessibilityElement()
        .accessibilityLabel("\(label): \(value == "–" ? "none yet" : value)")
    }
}

private struct StatTileFrame<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            content
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(.hairline, lineWidth: 1)
        }
    }
}

#Preview("Stats") {
    @Previewable @State var model = ProfileStatsModel(profiles: MockProfileService(), userId: Profile.sample.id)
    ProfileStatsCard(model: model)
        .padding(Spacing.screen)
        .task { await model.load() }
        .screenBackground()
        .preferredColorScheme(.dark)
}

#Preview("No scans") {
    @Previewable @State var model = ProfileStatsModel(profiles: MockProfileService(stats: .empty), userId: Profile.sample.id)
    ProfileStatsCard(model: model)
        .padding(Spacing.screen)
        .task { await model.load() }
        .screenBackground()
        .preferredColorScheme(.dark)
}
