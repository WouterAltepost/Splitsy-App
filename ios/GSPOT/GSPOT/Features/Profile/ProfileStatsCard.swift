import SwiftUI

@Observable @MainActor
final class ProfileStatsModel {
    enum State: Equatable {
        case loading
        case loaded(ProfileStats)
        case failed(String)
    }

    private(set) var state: State = .loading
    let profiles: any ProfileService
    let userId: UUID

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
    @Environment(\.profileSubject) private var subject
    let model: ProfileStatsModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// "Bars split at" opens the bars on a map and in a list (feedback round 6).
    @State private var isBarsPresented = false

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
            .accessibilityLabel("Loading \(subject.possessiveLower) stats")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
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
                        Text(subject.isMe
                             ? "Your personal best, perfect splits and recent average show up after your first split."
                             : "\(subject.possessive) personal best, perfect splits and recent average show up after their first split.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                    Spacer(minLength: 0)
                }
            }
            .accessibilityElement(children: .combine)
        case .loaded(let stats):
            grid(stats)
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
                if stats.barCount > 0 {
                    Button { isBarsPresented = true } label: {
                        StatTile(
                            value: "\(stats.barCount)", label: stats.barCount == 1 ? "Bar split at" : "Bars split at",
                            isHighlighted: false, showsDisclosure: true
                        )
                    }
                    .buttonStyle(PressableTileStyle())
                    .accessibilityHint("Shows the bars on a map and in a list")
                } else {
                    StatTile(value: "0", label: "Bars split at", isHighlighted: false)
                }
            }
            .sheet(isPresented: $isBarsPresented) {
                BarsSplitAtSheet(model: ProfileInsightsModel(profiles: model.profiles, userId: model.userId))
                    .environment(\.profileSubject, subject)
            }
    }
}

/// A tile that's a button: shrinks a little while pressed.
private struct PressableTileStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .sensoryFeedback(Haptics.selection, trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

/// Every bar someone split at: a map that fits them all (zoom and pan, tap a row to fly to it) and the list.
struct BarsSplitAtSheet: View {
    @State var model: ProfileInsightsModel
    @Environment(\.profileSubject) private var subject
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    switch model.state {
                    case .loading:
                        VStack(spacing: Spacing.s) {
                            SkeletonBlock(height: 300, cornerRadius: Radius.card)
                            ForEach(0..<3, id: \.self) { _ in SkeletonBlock(height: 52, cornerRadius: Radius.chip) }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("Loading bars")
                    case .failed(let message):
                        ErrorBanner(message: message) { await model.load() }
                    case .loaded(let insights):
                        YourBarsCard(bars: insights.bars, mapHeight: 300, isMapInteractive: true, showsHeader: false)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
            }
            .screenBackground()
            .navigationTitle(subject.isMe ? "Bars you split at" : "\(subject.possessive) bars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await model.load() }
        .presentationDetents([.large])
        .presentationBackground(Color.surfaceRaised)
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    /// Gold for achievements: a perfect personal best, or any perfect splits.
    let isHighlighted: Bool
    /// A chevron: the tile opens something.
    var showsDisclosure = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StatTileFrame {
            Text(value)
                .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(isHighlighted ? Color.gold : Color.foam)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: Spacing.xxs) {
                Text(label)
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .textCase(.uppercase)
                if showsDisclosure {
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.foamMuted)
                }
            }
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
