import CoreLocation
import SwiftUI

@Observable @MainActor
final class EventBarPickerModel {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var nearby: [NearbyBar] = []
    /// Name matches from the whole map, for a bar that isn't among the nearest.
    private(set) var searchResults: [Bar] = []
    private(set) var isSearching = false
    /// True when the list is sorted from the map's default centre because there's no location.
    private(set) var usesDefaultCenter = false
    var query = "" {
        didSet { scheduleSearch() }
    }

    private let barService: any BarService
    private let location: any LocationService
    private var searchTask: Task<Void, Never>?

    /// Plans are usually somewhere in town, not only around the corner.
    static let radiusM: Double = 10_000
    static let maxResults = 50

    init(barService: any BarService, location: any LocationService) {
        self.barService = barService
        self.location = location
    }

    func load() async {
        state = .loading
        let fix = location.permission == .allowed ? await location.currentLocation() : nil
        usesDefaultCenter = fix == nil
        let center = fix?.coordinate ?? Bar.defaultCenter
        do {
            nearby = try await barService.nearestBars(
                lat: center.latitude, lng: center.longitude, radiusM: Self.radiusM, maxResults: Self.maxResults
            )
            state = .loaded
        } catch {
            state = .failed(error.errorDescription ?? "Couldn't load bars.")
        }
    }

    var filteredNearby: [NearbyBar] {
        let term = Validation.trimmed(query)
        guard !term.isEmpty else { return nearby }
        return nearby.filter { $0.bar.name.localizedCaseInsensitiveContains(term) }
    }

    /// Server matches that aren't already in the nearby list.
    var otherResults: [Bar] {
        let shown = Set(filteredNearby.map(\.id))
        return searchResults.filter { !shown.contains($0.id) }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let term = Validation.trimmed(query)
        guard term.count >= 2 else {
            searchResults = []
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let results = (try? await barService.searchBars(name: term)) ?? []
            guard !Task.isCancelled else { return }
            searchResults = results
            isSearching = false
        }
    }
}

/// Known bars for a plan, nearest first, with a search across the whole map.
struct EventBarPickerSheet: View {
    let selected: Bar?
    let onChoose: (Bar) -> Void

    @State private var model: EventBarPickerModel
    @ScaledMetric(relativeTo: .headline) private var iconWidth: CGFloat = 28

    init(model: EventBarPickerModel, selected: Bar?, onChoose: @escaping (Bar) -> Void) {
        _model = State(initialValue: model)
        self.selected = selected
        self.onChoose = onChoose
    }

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            List {
                content
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Choose a bar")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search bars")
        }
        .task { await model.load() }
        .presentationDetents([.large])
        .presentationBackground(Color.surfaceRaised)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            Section {
                // VoiceOver hears "Finding bars" once; the blocks themselves are hidden.
                skeletonRow
                    .accessibilityElement()
                    .accessibilityLabel("Finding bars")
                ForEach(1..<3, id: \.self) { _ in skeletonRow }
            }
            .listRowBackground(Color.surface)
        case .failed(let message):
            ErrorBanner(message: message) { Task { await model.load() } }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        case .loaded:
            if !model.filteredNearby.isEmpty {
                Section {
                    ForEach(model.filteredNearby) { nearby in
                        row(nearby.bar, subtitle: subtitle(nearby.bar, distance: nearby.distanceM))
                    }
                } header: {
                    Text(model.usesDefaultCenter ? "In town" : "Nearest first")
                } footer: {
                    if model.usesDefaultCenter {
                        Text("Turn on location to sort bars by distance from you.")
                    }
                }
                .listRowBackground(Color.surface)
            }
            if !model.otherResults.isEmpty {
                Section("More bars") {
                    ForEach(model.otherResults) { bar in
                        row(bar, subtitle: bar.address ?? "")
                    }
                }
                .listRowBackground(Color.surface)
            }
            if model.filteredNearby.isEmpty && model.otherResults.isEmpty {
                Section {
                    if model.isSearching {
                        HStack(spacing: Spacing.s) {
                            ProgressView().tint(.foam)
                            Text("Searching…").textStyle(.callout).foregroundStyle(.foamMuted)
                        }
                    } else {
                        Text(model.query.isEmpty
                            ? "No bars on the map nearby yet. Add one from the map, or choose Other place."
                            : "No bar called \"\(Validation.trimmed(model.query))\". Add it from the map, or choose Other place.")
                            .textStyle(.callout)
                            .foregroundStyle(.foamMuted)
                    }
                }
                .listRowBackground(Color.surface)
            }
        }
    }

    private func row(_ bar: Bar, subtitle: String) -> some View {
        Button { onChoose(bar) } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "mappin.circle")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.foamMuted)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(bar.name).textStyle(.headline).foregroundStyle(.foam).lineLimit(2)
                    if !subtitle.isEmpty {
                        Text(subtitle).textStyle(.caption).foregroundStyle(.foamMuted).lineLimit(2)
                    }
                }
                Spacer(minLength: Spacing.xs)
                if selected?.id == bar.id {
                    Image(systemName: "checkmark").foregroundStyle(.foam).accessibilityHidden(true)
                }
            }
            .frame(minHeight: Spacing.minTouchTarget)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected?.id == bar.id ? .isSelected : [])
    }

    /// A loading placeholder in the shape of `row(_:subtitle:)`.
    private var skeletonRow: some View {
        HStack(spacing: Spacing.s) {
            SkeletonBlock(width: 22, height: 22, cornerRadius: 11)
                .frame(width: iconWidth)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                SkeletonBlock(width: 160)
                SkeletonBlock(width: 220, height: 12)
            }
        }
        .frame(minHeight: Spacing.minTouchTarget)
    }

    private func subtitle(_ bar: Bar, distance: Double) -> String {
        let distance = Measurement(value: distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        return [distance, bar.address].compactMap(\.self).joined(separator: " · ")
    }
}

#Preview {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            EventBarPickerSheet(
                model: EventBarPickerModel(barService: MockBarService(), location: MockLocationService(permission: .allowed)),
                selected: Bar.samples[0]
            ) { _ in }
        }
        .preferredColorScheme(.dark)
}
