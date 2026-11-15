import Charts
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
    @Environment(\.profileSubject) private var subject
    let model: ProfileInsightsModel

    var body: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.s) {
                SkeletonBlock(height: 210, cornerRadius: Radius.card)
                SkeletonBlock(height: 180, cornerRadius: Radius.card)
            }
            .accessibilityElement()
            .accessibilityLabel("Loading \(subject.possessiveLower) charts")
        case .failed(let message):
            ErrorBanner(message: message) { await model.load() }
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

// MARK: Your splits

/// Every split as one line, oldest on the left. Past 20 splits a toggle picks the last 10, 20, 50 or all of
/// them. One sentence on whether you're getting better sits on top. About how well you split, never how often.
struct RecentSplitsCard: View {
    @Environment(\.profileSubject) private var subject
    let history: [SplitPoint]

    enum Range: Hashable, CaseIterable {
        case last10, last20, last50, all

        var count: Int? {
            switch self {
            case .last10: 10
            case .last20: 20
            case .last50: 50
            case .all: nil
            }
        }

        var label: String {
            switch self {
            case .last10: "10"
            case .last20: "20"
            case .last50: "50"
            case .all: "All"
            }
        }
    }

    /// Up to this many splits the chart shows all of them and there's no toggle.
    static let toggleThreshold = 20
    /// The form sentence compares the average of the last this-many splits with the ones before.
    static let formWindow = 5
    /// A change smaller than this many points reads as "steady".
    static let steadyMargin = 3.0

    @State private var range: Range = .last20
    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sorted: [SplitPoint] { history.sorted { $0.createdAt < $1.createdAt } }

    private var showsToggle: Bool { history.count > Self.toggleThreshold }

    /// The 50 option only once there are more than 50 splits.
    private var ranges: [Range] {
        Range.allCases.filter { range in
            guard let count = range.count else { return true }
            return count < history.count && (count <= Self.toggleThreshold || history.count > count)
        }
    }

    private var shown: [SplitPoint] {
        guard showsToggle, let count = range.count else { return sorted }
        return Array(sorted.suffix(count))
    }

    var body: some View {
        let shown = shown
        Card {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(shown.count))
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        if let form = Self.form(for: history) {
                            Label(form.text, systemImage: form.systemImage)
                                .textStyle(.callout)
                                .foregroundStyle(form.isUp ? Color.gold : Color.foamMuted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if showsToggle {
                    Picker("Splits shown", selection: $range.animation(Motion.respecting(reduceMotion, Motion.standard))) {
                        ForEach(ranges, id: \.self) { range in
                            Text(range == .all ? "All" : "Last \(range.label)").tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .sensoryFeedback(Haptics.selection, trigger: range)
                }
                SplitLineChart(points: shown, hasAppeared: hasAppeared || reduceMotion)
                    .frame(height: 170)
                HStack {
                    Text(shown.first.map { $0.createdAt.formatted(.dateTime.day().month(.abbreviated)) } ?? "Older")
                    Spacer()
                    Text("Latest")
                }
                .textStyle(.caption)
                .foregroundStyle(.foamMuted)
                .accessibilityHidden(true)
            }
        }
        .onAppear {
            withAnimation(Motion.respecting(reduceMotion, Motion.standard).delay(reduceMotion ? 0 : 0.1)) { hasAppeared = true }
        }
    }

    private func title(_ count: Int) -> String {
        if count == 1 { return "\(subject.possessive) first split" }
        if !showsToggle || range == .all { return "All \(subject.possessiveLower) splits" }
        return "\(subject.possessive) last \(count) splits"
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
            return Form(text: "Getting better: up \(points) on the \(formWindow) before", systemImage: "arrow.up.right", isUp: true)
        }
        if change <= -steadyMargin {
            return Form(text: "A bit off: down \(points) on the \(formWindow) before", systemImage: "arrow.down.right", isUp: false)
        }
        return Form(text: "Steady: about the same as the \(formWindow) before", systemImage: "arrow.right", isUp: false)
    }
}

/// The scores as one line, evenly spaced (split by split, not by date), 0 to 100, with your average dashed.
/// Dots while there are few enough to read; the latest one always stands out.
private struct SplitLineChart: View {
    let points: [SplitPoint]
    let hasAppeared: Bool

    private var average: Double? {
        guard !points.isEmpty else { return nil }
        return Double(points.map(\.score).reduce(0, +)) / Double(points.count)
    }

    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                let score = hasAppeared ? point.score : 0
                AreaMark(x: .value("Split", index + 1), y: .value("Score", score))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(
                        colors: [Color.foam.opacity(0.18), Color.foam.opacity(0)],
                        startPoint: .top, endPoint: .bottom
                    ))
                LineMark(x: .value("Split", index + 1), y: .value("Score", score))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.foam)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if points.count <= 20 || index == points.count - 1 {
                    PointMark(x: .value("Split", index + 1), y: .value("Score", score))
                        .symbolSize(index == points.count - 1 ? 70 : 28)
                        .foregroundStyle(point.score == 100 ? Color.gold : (index == points.count - 1 ? Color.foam : Color.foamMuted))
                }
            }
            if let average, points.count > 1 {
                RuleMark(y: .value("Average", hasAppeared ? average : 0))
                    .foregroundStyle(Color.foamMuted.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text("avg \(Int(average.rounded()))")
                            .textStyle(.caption)
                            .foregroundStyle(.foamMuted)
                    }
            }
        }
        .chartYScale(domain: 0...100)
        .chartXScale(domain: 0.5...(Double(max(points.count, 1)) + 0.5))
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 50, 100]) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.hairline)
                AxisValueLabel().foregroundStyle(Color.foamMuted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your scores, oldest first")
        .accessibilityValue(points.suffix(20).map { "\($0.score)" }.joined(separator: ", "))
    }
}

// MARK: Tiers

/// How your splits land: the share of each tier, best first.
struct TierBreakdownCard: View {
    @Environment(\.profileSubject) private var subject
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
                Text("How \(subject.possessiveLower) splits land")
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
    @Environment(\.profileSubject) private var subject
    let bars: [ProfileBar]
    var mapHeight: CGFloat = 170
    /// The "Bars split at" panel: pan and zoom, since bars can be countries apart.
    var isMapInteractive = false
    var showsHeader = true

    @State private var focused: UUID?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    if showsHeader {
                        Text("\(subject.possessive) bars")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                    }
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
        .onChange(of: focused, initial: true) {
            withAnimation(Motion.standard) { position = cameraPosition }
        }
    }

    private var map: some View {
        Map(position: $position, interactionModes: isMapInteractive ? [.pan, .zoom] : []) {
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
        .frame(height: mapHeight)
        .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .allowsHitTesting(isMapInteractive)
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
        // Bars countries apart still fit, up to the whole map.
        let span = MKCoordinateSpan(
            latitudeDelta: min(170, max(0.01, (maxLat - minLat) * 1.6)),
            longitudeDelta: min(350, max(0.01, (maxLng - minLng) * 1.6))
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
                            .accessibilityLabel(subject.isMe ? "You hold the crown" : "Holds the crown")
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
