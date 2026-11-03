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
    let model: ProfileInsightsModel

    var body: some View {
        switch model.state {
        case .loading:
            VStack(spacing: Spacing.s) {
                SkeletonBlock(height: 240, cornerRadius: Radius.card)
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
                SplitTrendCard(history: insights.history)
                TierBreakdownCard(history: insights.history)
                YourBarsCard(bars: insights.bars)
            }
        }
    }
}

// MARK: Trend

/// Every split as a dot, a line through the rolling average of the last five, and your all-time average.
struct SplitTrendCard: View {
    let history: [SplitPoint]

    enum Range: String, CaseIterable, Identifiable {
        case month = "30 days"
        case all = "All"
        var id: String { rawValue }
    }

    @State private var range: Range = .all
    @State private var selected: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: [SplitPoint] {
        guard range == .month else { return history }
        let start = Date.now.addingTimeInterval(-30 * 86_400)
        return history.filter { $0.createdAt >= start }
    }

    /// The rolling average of the last five splits, at each split.
    private var trend: [(date: Date, value: Double)] {
        let points = shown
        return points.indices.map { index in
            let window = points[max(0, index - 4)...index]
            return (points[index].createdAt, Double(window.map(\.score).reduce(0, +)) / Double(window.count))
        }
    }

    private var average: Double? {
        guard !shown.isEmpty else { return nil }
        return Double(shown.map(\.score).reduce(0, +)) / Double(shown.count)
    }

    private var selectedPoint: SplitPoint? {
        guard let selected else { return nil }
        return shown.min { abs($0.createdAt.timeIntervalSince(selected)) < abs($1.createdAt.timeIntervalSince(selected)) }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your splits")
                            .textStyle(.headline)
                            .foregroundStyle(.foam)
                        Text(caption)
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: Spacing.xs)
                    Picker("Range", selection: $range) {
                        ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                if shown.isEmpty {
                    Text("No splits in the last 30 days.")
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    chart
                        .frame(height: 180)
                        .animation(Motion.respecting(reduceMotion, Motion.standard), value: range)
                }
            }
        }
        .sensoryFeedback(Haptics.selection, trigger: range)
    }

    private var caption: String {
        if let point = selectedPoint {
            return "\(point.score) · \(point.createdAt.formatted(.dateTime.day().month(.abbreviated)))"
        }
        let count = shown.count == 1 ? "1 split" : "\(shown.count) splits"
        return "\(count) · average \(CompetitionCopy.average(average))"
    }

    private var chart: some View {
        Chart {
            if let average {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(Color.gold.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            ForEach(shown) { point in
                PointMark(x: .value("Date", point.createdAt), y: .value("Score", point.score))
                    .foregroundStyle((point.tier ?? .decent).color)
                    .symbolSize(point.scanId == selectedPoint?.scanId ? 110 : 40)
            }
            ForEach(trend, id: \.date) { entry in
                LineMark(x: .value("Date", entry.date), y: .value("Trend", entry.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.foam.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            if let point = selectedPoint {
                RuleMark(x: .value("Selected", point.createdAt))
                    .foregroundStyle(Color.foamFaint)
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 50, 100]) { _ in
                AxisGridLine().foregroundStyle(Color.hairline)
                AxisValueLabel().foregroundStyle(Color.foamMuted)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Color.foamMuted)
            }
        }
        .chartXSelection(value: $selected)
        .accessibilityLabel("Your splits over time")
        .accessibilityValue(caption)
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
