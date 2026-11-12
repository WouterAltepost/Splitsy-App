import MapKit
import SwiftUI

@Observable @MainActor
final class ProfileInsightsModel {
    enum State: Equatable {
        case loading
        case loaded(ProfileInsights)
        case failed(String)
    }

    private(set) var state: State = .loading
    private let profiles: any ProfileService
    private let userId: UUID

    init(profiles: any ProfileService, userId: UUID) {
        self.profiles = profiles
        self.userId = userId
    }

    /// Keeps the charts on screen while refreshing.
    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await profiles.insights(userId: userId))
        } catch {
            if case .loaded = state { return }
            state = .failed(error.errorDescription ?? "Couldn't load your charts.")
        }
    }
}

/// The charts and "Your bars" under the stats. All about how well you split, never how much you drink.
struct ProfileInsightsSection: View {
    let model: ProfileInsightsModel

    var body: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.s) {
                SkeletonBlock(height: 210, cornerRadius: Radius.card)
                SkeletonBlock(height: 180, cornerRadius: Radius.card)
            }
            .accessibilityElement()
            .accessibilityLabel("Loading your charts")
        case .failed(let message):
            ErrorBanner(message: message) { Task { await model.load() } }
        case .loaded(let insights) where insights.history.isEmpty:
            EmptyView()
        case .loaded(let insights):
            VStack(spacing: Spacing.s) {
                RecentSplitsCard(history: insights.history)
                TierBreakdownCard(history: insights.history)
                YourBarsCard(bars: insights.bars)
            }
        }
    }
}

// MARK: Recent form

/// Your last ten splits as plain bars, newest on the right, and one sentence on whether you're getting better.
/// Built to read at a glance: no axes, no dates, each bar carries its own score.
struct RecentSplitsCard: View {
    let history: [SplitPoint]

    /// How many splits the card shows. Matches the skill level, which also looks at the last ten.
    static let shownCount = 10
    /// The form sentence compares the average of the last this-many splits with the ones before.
    static let formWindow = 5
    /// A change smaller than this many points reads as "steady".
    static let steadyMargin = 3.0

    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var recent: [SplitPoint] {
        Array(history.sorted { $0.createdAt < $1.createdAt }.suffix(Self.shownCount))
    }

    var body: some View {
        let recent = recent
        Card {
            VStack(alignment: .leading, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(recent.count == 1 ? "Your last split" : "Your last \(recent.count) splits")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    if let form = Self.form(for: history) {
                        Label(form.text, systemImage: form.systemImage)
                            .textStyle(.callout)
                            .foregroundStyle(form.isUp ? Color.gold : Color.foamMuted)
                    }
                }
                bars(recent)
                HStack {
                    Text("Older")
                    Spacer()
                    Text("Latest")
                }
                .textStyle(.caption)
                .foregroundStyle(.foamFaint)
                .accessibilityHidden(true)
            }
        }
        .onAppear {
            withAnimation(Motion.respecting(reduceMotion, Motion.standard).delay(reduceMotion ? 0 : 0.1)) { hasAppeared = true }
        }
    }

    private func bars(_ recent: [SplitPoint]) -> some View {
        HStack(alignment: .bottom, spacing: Spacing.xs) {
            ForEach(Array(recent.enumerated()), id: \.element.id) { index, point in
                let isLatest = index == recent.count - 1
                VStack(spacing: Spacing.xxs) {
                    Text("\(point.score)")
                        .textStyle(.caption)
                        .monospacedDigit()
                        .foregroundStyle(isLatest || point.score == 100 ? Color.foam : Color.foamMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill((point.tier ?? .decent).color)
                                .frame(height: barHeight(point.score, max: proxy.size.height))
                        }
                    }
                }
                .frame(maxWidth: 34)
                .frame(maxWidth: .infinity)
            }
            // Keep the bars the same width while you have fewer than ten splits.
            ForEach(recent.count..<Self.shownCount, id: \.self) { _ in
                Color.clear.frame(maxWidth: 34).frame(maxWidth: .infinity)
            }
        }
        .frame(height: 120)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your last \(recent.count) splits, oldest first")
        .accessibilityValue(recent.map { "\($0.score)" }.joined(separator: ", "))
    }

    /// Never fully flat, so a missed G still shows as a sliver.
    private func barHeight(_ score: Int, max height: CGFloat) -> CGFloat {
        guard hasAppeared else { return 4 }
        return Swift.max(4, height * CGFloat(score) / 100)
    }

    struct Form: Equatable {
        let text: String
        let systemImage: String
        let isUp: Bool
    }

    /// Compares your last five splits with the five before them. Nil until there's something to compare.
    static func form(for history: [SplitPoint]) -> Form? {
        let sorted = history.sorted { $0.createdAt < $1.createdAt }
        guard sorted.count > formWindow else { return nil }
        let latest = sorted.suffix(formWindow)
        let before = sorted.dropLast(formWindow).suffix(formWindow)
        let latestAverage = Double(latest.map(\.score).reduce(0, +)) / Double(latest.count)
        let beforeAverage = Double(before.map(\.score).reduce(0, +)) / Double(before.count)
        let change = latestAverage - beforeAverage
        let points = Int(abs(change).rounded())
        if change >= steadyMargin {
            return Form(text: "Getting better: up \(points) on your \(formWindow) before", systemImage: "arrow.up.right", isUp: true)
        }
        if change <= -steadyMargin {
            return Form(text: "A bit off: down \(points) on your \(formWindow) before", systemImage: "arrow.down.right", isUp: false)
        }
        return Form(text: "Steady: about the same as your \(formWindow) before", systemImage: "arrow.right", isUp: false)
    }
}

// MARK: Tiers

/// How your splits land: the share of each tier, best first.
struct TierBreakdownCard: View {
    let history: [SplitPoint]

    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rows: [(tier: Tier, count: Int)] {
        Tier.allCases.map { tier in (tier, history.filter { $0.tier == tier }.count) }
    }

    var body: some View {
        let total = max(1, history.count)
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("How your splits land")
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                ForEach(rows, id: \.tier) { row in
                    let share = Double(row.count) / Double(total)
                    HStack(spacing: Spacing.s) {
                        Text(row.tier.label)
                            .textStyle(.callout)
                            .foregroundStyle(.foam)
                            .frame(width: 112, alignment: .leading)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.surfaceRaised)
                                Capsule()
                                    .fill(row.tier.color)
                                    .frame(width: max(row.count > 0 ? 6 : 0, geometry.size.width * (hasAppeared ? share : 0)))
                            }
                        }
                        .frame(height: 10)
                        Text(share.formatted(.percent.precision(.fractionLength(0))))
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.tier.label): \(row.count) of \(history.count)")
                }
            }
        }
        .onAppear {
            withAnimation(Motion.respecting(reduceMotion, Motion.standard).delay(reduceMotion ? 0 : 0.1)) { hasAppeared = true }
        }
    }
}

// MARK: Bars

/// Every bar where you split a G: a small map and the list, with your best there and the crowns you hold.
struct YourBarsCard: View {
    let bars: [ProfileBar]

    @State private var focused: UUID?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Your bars")
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                    Spacer()
                    Text(bars.count == 1 ? "1 bar" : "\(bars.count) bars")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                }
                if bars.isEmpty {
                    Text("Split a G at a bar and it shows up here.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                } else {
                    map
                    VStack(spacing: 0) {
                        ForEach(bars) { bar in
                            Button {
                                withAnimation(Motion.standard) { focused = focused == bar.id ? nil : bar.id }
                            } label: {
                                row(bar)
                            }
                            .buttonStyle(.plain)
                            if bar.id != bars.last?.id {
                                Rectangle().fill(.hairline).frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
        .sensoryFeedback(Haptics.selection, trigger: focused)
    }

    private var map: some View {
        Map(position: .constant(cameraPosition), interactionModes: []) {
            ForEach(bars) { bar in
                Annotation(bar.name, coordinate: bar.coordinate, anchor: .center) {
                    ZStack {
                        Circle()
                            .fill(bar.holdsCrown ? Color.gold : Color.foam)
                            .frame(width: focused == bar.id ? 18 : 12, height: focused == bar.id ? 18 : 12)
                            .overlay { Circle().stroke(Color.stout, lineWidth: 2) }
                        if bar.holdsCrown {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.gold)
                                .offset(y: -14)
                        }
                    }
                }
                .annotationTitles(focused == bar.id ? .visible : .hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: 170)
        .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// All bars in view, or the tapped one up close.
    private var cameraPosition: MapCameraPosition {
        if let focused, let bar = bars.first(where: { $0.id == focused }) {
            return .region(MKCoordinateRegion(center: bar.coordinate, latitudinalMeters: 900, longitudinalMeters: 900))
        }
        let lats = bars.map(\.lat)
        let lngs = bars.map(\.lng)
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLng = lngs.min(), let maxLng = lngs.max() else {
            return .automatic
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.01, (maxLat - minLat) * 1.6), longitudeDelta: max(0.01, (maxLng - minLng) * 1.6)
        )
        return .region(MKCoordinateRegion(center: center, span: span))
    }

    private func row(_ bar: ProfileBar) -> some View {
        HStack(spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.xxs) {
                    Text(bar.name)
                        .textStyle(.headline)
                        .foregroundStyle(.foam)
                        .lineLimit(1)
                    if bar.holdsCrown {
                        Image(systemName: "crown.fill")
                            .font(.caption)
                            .foregroundStyle(.gold)
                            .accessibilityLabel("You hold the crown")
                    }
                }
                Text("\(bar.splitCount == 1 ? "1 split" : "\(bar.splitCount) splits") · last \(bar.lastSplitAt.formatted(.relative(presentation: .named)))")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: Spacing.xs)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(bar.bestScore)")
                    .textStyle(.scoreSmall)
                    .foregroundStyle(bar.bestScore == 100 ? Color.gold : Color.foam)
                Text("best")
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
            }
        }
        .padding(.vertical, Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Insights") {
    @Previewable @State var model = ProfileInsightsModel(profiles: MockProfileService(), userId: Profile.sample.id)
    ScrollView {
        ProfileInsightsSection(model: model)
            .padding(Spacing.screen)
    }
    .task { await model.load() }
    .screenBackground()
    .preferredColorScheme(.dark)
}
