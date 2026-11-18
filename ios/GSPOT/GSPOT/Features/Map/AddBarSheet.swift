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
    /// The user's own position, for "Suggest it at your location" (you're standing in the bar).
    let userLocation: CLLocation?
    private let knownBars: [Bar]

    private static let searchDebounce: Duration = .milliseconds(300)
    /// A zoomed-in map would limit the search to a few streets: search at least this far around its middle (~15 km).
    private static let minimumSearchSpan: CLLocationDegrees = 0.14
    /// The id used while "Suggest it at your location" is being added.
    static let hereId = "here"

    init(barService: any BarService, region: MKCoordinateRegion, origin: CLLocation?, knownBars: [Bar]) {
        self.barService = barService
        self.region = MKCoordinateRegion(
            center: region.center,
            span: MKCoordinateSpan(
                latitudeDelta: max(region.span.latitudeDelta, Self.minimumSearchSpan),
                longitudeDelta: max(region.span.longitudeDelta, Self.minimumSearchSpan * 1.6)
            )
        )
        self.origin = origin ?? CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
        self.userLocation = origin
        self.knownBars = knownBars
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "Suggest it at your location" is offered once a name is typed and the phone knows where it is.
    var canSuggestHere: Bool {
        userLocation != nil && trimmedQuery.count >= 2
    }

    /// Places not on the map yet: these are the suggestions, so they come first.
    func newPlaces(in places: [PlaceResult]) -> [PlaceResult] {
        places.filter { !isOnMap($0) }
    }

    func placesOnMap(in places: [PlaceResult]) -> [PlaceResult] {
        places.filter(isOnMap)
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

    /// The bar isn't in Apple Maps (or is filed under another name): suggest the typed name at the user's position,
    /// with the street address Apple has for that spot. It's checked like any other suggestion.
    func suggestHere() async -> AddBarResult? {
        guard let userLocation, addingPlaceId == nil, canSuggestHere else { return nil }
        addingPlaceId = Self.hereId
        addError = nil
        defer { addingPlaceId = nil }
        let spot = await Self.addressItem(at: userLocation)
        let bar = NewBar(
            name: String(trimmedQuery.prefix(120)),
            address: spot?.address?.shortAddress ?? spot?.address?.fullAddress,
            lat: userLocation.coordinate.latitude,
            lng: userLocation.coordinate.longitude,
            country: spot?.addressRepresentations?.region?.identifier
        )
        do {
            return try await barService.addBar(bar)
        } catch {
            addError = error.errorDescription ?? "Couldn't add that bar."
            return nil
        }
    }

    /// Apple Maps' address for a spot (free, no key). Nil without a network or a match; the suggestion works without it.
    private static func addressItem(at location: CLLocation) async -> MKMapItem? {
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        return try? await request.mapItems.first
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
                systemImage: "plus.magnifyingglass",
                title: "Know a bar that pours stout?",
                message: "Type its name to find it in Apple Maps, then tap it to suggest it. Standing in it? You can suggest it at your location. We check every suggestion before it goes on the map for everyone. Until then only you see it, and your splits there count once it's approved."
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
            VStack(spacing: Spacing.l) {
                EmptyState(
                    systemImage: "mappin.slash",
                    title: "Not in Apple Maps",
                    message: model.canSuggestHere
                        ? "Try another spelling or move the map closer to the bar. Standing in it? Suggest it at your location."
                        : "Try another spelling, or move the map closer to the bar first."
                )
                if model.canSuggestHere {
                    PrimaryButton("Suggest “\(model.trimmedQuery)” here", systemImage: "location.fill",
                                  isLoading: model.addingPlaceId == AddBarModel.hereId) {
                        suggestHere()
                    }
                    .padding(.horizontal, Spacing.screen)
                }
                Spacer()
            }
        case .results(let places):
            let newPlaces = model.newPlaces(in: places)
            let onMap = model.placesOnMap(in: places)
            List {
                if !newPlaces.isEmpty {
                    Section {
                        ForEach(newPlaces) { placeButton($0, isOnMap: false) }
                    } header: {
                        sectionHeader("Tap to suggest")
                    }
                }
                if model.canSuggestHere {
                    Section {
                        Button(action: suggestHere) {
                            SuggestHereRow(name: model.trimmedQuery, isAdding: model.addingPlaceId == AddBarModel.hereId)
                        }
                        .disabled(model.addingPlaceId != nil)
                        .listRowBackground(Color.surface)
                    } header: {
                        sectionHeader("Not in the list?")
                    }
                }
                if !onMap.isEmpty {
                    Section {
                        ForEach(onMap) { placeButton($0, isOnMap: true) }
                    } header: {
                        sectionHeader("Already on the map")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .textStyle(.caption)
            .foregroundStyle(.foamMuted)
            .textCase(nil)
    }

    private func placeButton(_ place: PlaceResult, isOnMap: Bool) -> some View {
        Button {
            Task {
                // The map swaps this sheet for the bar's sheet, so there's no dismiss here.
                if let result = await model.add(place) { onFinish(result) }
            }
        } label: {
            PlaceRow(
                place: place,
                distance: model.distance(to: place),
                isOnMap: isOnMap,
                isAdding: model.addingPlaceId == place.id
            )
        }
        .disabled(model.addingPlaceId != nil)
        .listRowBackground(Color.surface)
        .listRowSeparatorTint(.hairline)
    }

    private func suggestHere() {
        Task {
            if let result = await model.suggestHere() { onFinish(result) }
        }
    }
}

/// "Suggest “name” at your location", for a bar Apple Maps doesn't know (or files under another name).
private struct SuggestHereRow: View {
    let name: String
    let isAdding: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "location.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.gold)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Suggest “\(name)” here")
                    .textStyle(.headline)
                    .foregroundStyle(.foam)
                    .lineLimit(2)
                Text("At your location. Use this when you're in the bar.")
                    .textStyle(.callout)
                    .foregroundStyle(.foamMuted)
            }
            Spacer(minLength: Spacing.xs)
            if isAdding { ProgressView().tint(.foam) }
        }
        .frame(minHeight: Spacing.minTouchTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Suggests a bar with this name at your current location.")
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
                VStack(alignment: .trailing, spacing: Spacing.xxs) {
                    if !isOnMap {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.gold)
                            .accessibilityHidden(true)
                    }
                    Text(Measurement(value: distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
                        .textStyle(.caption)
                        .foregroundStyle(.foamMuted)
                        .monospacedDigit()
                }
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
