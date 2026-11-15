import MapKit
import SwiftUI

@Observable @MainActor
final class AddBarModel {
    enum SearchState: Equatable {
        case idle
        case searching
        case results([PlaceResult])
        case failed(String)
    }

    var query = ""
    private(set) var state: SearchState = .idle
    private(set) var addingPlaceId: String?
    private(set) var addError: String?

    private let barService: any BarService
    private let region: MKCoordinateRegion
    /// Distances are measured from here: the user if there's a fix, otherwise the middle of the map.
    private let origin: CLLocation
    private let knownBars: [Bar]

    private static let searchDebounce: Duration = .milliseconds(300)

    init(barService: any BarService, region: MKCoordinateRegion, origin: CLLocation?, knownBars: [Bar]) {
        self.barService = barService
        self.region = region
        self.origin = origin ?? CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
        self.knownBars = knownBars
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Call from `.task(id: query)`: a new keystroke cancels the previous wait.
    func search() async {
        let query = trimmedQuery
        guard query.count >= 2 else {
            state = .idle
            return
        }
        try? await Task.sleep(for: Self.searchDebounce)
        guard !Task.isCancelled else { return }

        if case .results = state {} else { state = .searching }
        do {
            let places = try await barService.searchPlaces(query: query, region: region)
            guard !Task.isCancelled else { return }
            state = .results(places.sorted { distance(to: $0) < distance(to: $1) })
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.errorDescription ?? "Search isn't working right now.")
        }
    }

    func retry() async {
        state = .searching
        await search()
    }

    func distance(to place: PlaceResult) -> CLLocationDistance {
        origin.distance(from: CLLocation(latitude: place.lat, longitude: place.lng))
    }

    /// A bar already loaded on the map with the same name within 30 m (the server's dedupe rule).
    func isOnMap(_ place: PlaceResult) -> Bool {
        let location = CLLocation(latitude: place.lat, longitude: place.lng)
        return knownBars.contains {
            $0.name.localizedCaseInsensitiveCompare(place.name) == .orderedSame
                && location.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) <= 30
        }
    }

    /// Adds the place as a bar. `nil` when it failed; `addError` then says why.
    func add(_ place: PlaceResult) async -> AddBarResult? {
        guard addingPlaceId == nil else { return nil }
        addingPlaceId = place.id
        addError = nil
        defer { addingPlaceId = nil }
        do {
            return try await barService.addBar(place.newBar)
        } catch {
            addError = error.errorDescription ?? "Couldn't add that bar."
            return nil
        }
    }
}

/// Search Apple Maps for a bar and add it to the map.
struct AddBarSheet: View {
    let onFinish: (AddBarResult) -> Void

    @State private var model: AddBarModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isSearchFocused: Bool

    init(model: AddBarModel, onFinish: @escaping (AddBarResult) -> Void) {
        _model = State(initialValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            content
                .screenBackground()
                .navigationTitle("Suggest a bar")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Bar or pub name")
                .searchFocused($isSearchFocused)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if let addError = model.addError {
                        ErrorBanner(message: addError)
                            .padding(.horizontal, Spacing.screen)
                            .padding(.bottom, Spacing.xs)
                            .transition(Motion.transition(reduceMotion, .move(edge: .bottom).combined(with: .opacity)))
                    }
                }
        }
        .task(id: model.query) { await model.search() }
        .onAppear { isSearchFocused = true }
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.state)
        .animation(Motion.respecting(reduceMotion, Motion.standard), value: model.addError)
        .presentationDetents([.large])
        .presentationBackground(Color.surfaceRaised)
        .interactiveDismissDisabled(model.addingPlaceId != nil)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            EmptyState(
                systemImage: "magnifyingglass",
                title: "Find a bar",
                message: "Search for a bar or pub near the map area that pours stout. We check every suggestion before it goes on the map for everyone. Until then only you see it, and your splits there count once it's approved."
            )
        case .searching:
            VStack(spacing: Spacing.xs) {
                ForEach(0..<5, id: \.self) { _ in PlaceSkeletonRow() }
                Spacer()
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.s)
        case .failed(let message):
            VStack {
                ErrorBanner(message: message) {
                    Task { await model.retry() }
                }
                Spacer()
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.s)
        case .results(let places) where places.isEmpty:
            EmptyState(
                systemImage: "mappin.slash",
                title: "No matches",
                message: "Try another name, or move the map closer to the bar first."
            )
        case .results(let places):
            List(places) { place in
                Button {
                    Task {
                        // The map swaps this sheet for the bar's sheet, so there's no dismiss here.
                        if let result = await model.add(place) { onFinish(result) }
                    }
                } label: {
                    PlaceRow(
                        place: place,
                        distance: model.distance(to: place),
                        isOnMap: model.isOnMap(place),
                        isAdding: model.addingPlaceId == place.id
                    )
                }
                .disabled(model.addingPlaceId != nil)
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }
}

private struct PlaceRow: View {
    let place: PlaceResult
    let distance: CLLocationDistance
    let isOnMap: Bool
    let isAdding: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(place.name)
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                if let address = place.address {
                    Text(address)
                        .textStyle(.callout)
                        .foregroundStyle(.foamMuted)
                        .lineLimit(2)
                }
                if isOnMap {
                    Label("On the map", systemImage: "checkmark.circle.fill")
                        .textStyle(.caption)
                        .foregroundStyle(.moss)
                }
            }
            Spacer(minLength: Spacing.xs)
            if isAdding {
                ProgressView().tint(.foam)
            } else {
                Text(Measurement(value: distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
                    .textStyle(.caption)
                    .foregroundStyle(.foamMuted)
                    .monospacedDigit()
            }
        }
        .frame(minHeight: Spacing.minTouchTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(isOnMap ? "Already on the map. Opens the bar." : "Adds this bar to the map.")
    }
}

private struct PlaceSkeletonRow: View {
    var body: some View {
        Card(padding: Spacing.s) {
            HStack {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SkeletonBlock(width: 160)
                    SkeletonBlock(width: 220, height: 12)
                }
                Spacer()
                SkeletonBlock(width: 40, height: 12)
            }
        }
    }
}

#Preview {
    Color.stout.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            AddBarSheet(
                model: AddBarModel(
                    barService: MockBarService(),
                    region: MKCoordinateRegion(center: Bar.defaultCenter, latitudinalMeters: 2000, longitudinalMeters: 2000),
                    origin: nil,
                    knownBars: Bar.samples
                ),
                onFinish: { _ in }
            )
        }
        .preferredColorScheme(.dark)
}
