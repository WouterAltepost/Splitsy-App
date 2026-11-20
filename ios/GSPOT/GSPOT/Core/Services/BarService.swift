import Foundation
import MapKit
import Supabase
import UIKit

nonisolated enum BarServiceError: LocalizedError, Equatable {
    case network
    /// The caller has no profile yet (`profile_required`).
    case profileRequired
    /// `invalid_bar_name`, `invalid_coordinates`, `invalid_feature` or `bar_not_found`.
    case invalid
    /// Apple Maps search failed for a reason other than "no results".
    case searchFailed
    /// Too many reports in a day.
    case rateLimited
    /// Three suggestions or reports turned out wrong within 90 days: paused for 30 days (feedback round 6).
    case tipsLocked
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network: "You're offline. Check your connection and try again."
        case .profileRequired: "Finish setting up your profile first."
        case .invalid: "That place can't be added. Try another one."
        case .searchFailed: "Search isn't working right now. Try again in a moment."
        case .rateLimited: "That's a lot for one day. Try again tomorrow."
        case .tipsLocked: "Three of your recent bar tips weren't right, so suggesting and reporting bars is paused for 30 days."
        case .unknown(let message): message
        }
    }
}

/// The visible part of the map, in degrees. No anti-meridian handling (not needed for the MVP).
nonisolated struct MapBounds: Equatable, Sendable {
    let minLat: Double
    let minLng: Double
    let maxLat: Double
    let maxLng: Double

    init(minLat: Double, minLng: Double, maxLat: Double, maxLng: Double) {
        self.minLat = minLat
        self.minLng = minLng
        self.maxLat = maxLat
        self.maxLng = maxLng
    }

    init(region: MKCoordinateRegion) {
        let halfLat = region.span.latitudeDelta / 2
        let halfLng = region.span.longitudeDelta / 2
        self.init(
            minLat: max(region.center.latitude - halfLat, -90),
            minLng: max(region.center.longitude - halfLng, -180),
            maxLat: min(region.center.latitude + halfLat, 90),
            maxLng: min(region.center.longitude + halfLng, 180)
        )
    }

    /// Grows each side by `fraction` of the span, so short pans stay inside what's already loaded.
    func padded(by fraction: Double) -> MapBounds {
        let padLat = (maxLat - minLat) * fraction
        let padLng = (maxLng - minLng) * fraction
        return MapBounds(
            minLat: max(minLat - padLat, -90),
            minLng: max(minLng - padLng, -180),
            maxLat: min(maxLat + padLat, 90),
            maxLng: min(maxLng + padLng, 180)
        )
    }

    func contains(_ other: MapBounds) -> Bool {
        other.minLat >= minLat && other.maxLat <= maxLat && other.minLng >= minLng && other.maxLng <= maxLng
    }

    func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        (minLat...maxLat).contains(coordinate.latitude) && (minLng...maxLng).contains(coordinate.longitude)
    }
}

/// A place from Apple Maps search that could become a bar.
nonisolated struct PlaceResult: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let address: String?
    let lat: Double
    let lng: Double
    var country: String? = nil

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    var newBar: NewBar {
        NewBar(name: name, address: address, lat: lat, lng: lng, country: country)
    }
}

nonisolated enum AddBarResult: Equatable, Sendable {
    case added(Bar)
    /// The server found the same bar within 30 m and returned it instead of inserting.
    case alreadyOnMap(Bar)

    var bar: Bar {
        switch self {
        case .added(let bar), .alreadyOnMap(let bar): bar
        }
    }
}

/// Bars on the map, nearest bars, adding bars and crew highlights.
protocol BarService: AnyObject {
    /// Bars inside `bounds`: confirmed first, then newest, at most 500.
    func barsInBounds(_ bounds: MapBounds) async throws(BarServiceError) -> [Bar]
    /// Every bar, for the map's local copy (`BarCache`). Paged, 1,000 rows at a time.
    func allBars() async throws(BarServiceError) -> [Bar]
    /// Asks the server to look up the map cells in view that nobody has imported yet, and says how far along
    /// they are (`request_bar_cells`). Safe to call again while cells are pending.
    func requestBarCells(_ bounds: MapBounds) async throws(BarServiceError) -> BarCellSummary
    /// Bars within `radiusM` of the point, nearest first.
    func nearestBars(lat: Double, lng: Double, radiusM: Double, maxResults: Int) async throws(BarServiceError) -> [NearbyBar]
    /// Inserts an unconfirmed bar, or returns the existing one when it's a duplicate.
    func addBar(_ bar: NewBar) async throws(BarServiceError) -> AddBarResult
    /// "Your crew's best here": up to 3 rows, highest score first.
    func crewHighlights(barId: UUID) async throws(BarServiceError) -> [CrewHighlight]
    /// Apple Maps places matching `query` in `region`, limited to nightlife, restaurants and breweries.
    func searchPlaces(query: String, region: MKCoordinateRegion) async throws(BarServiceError) -> [PlaceResult]
    /// Apple Maps nightlife places within `radiusM` of a point, for the scanner's bar picker.
    func nearbyPlaces(around coordinate: CLLocationCoordinate2D, radiusM: Double) async throws(BarServiceError) -> [PlaceResult]
    /// Sets the caller's pour rating (1...10). Returns the bar with fresh aggregates.
    func rateBar(id: UUID, rating: Int) async throws(BarServiceError) -> Bar
    /// Removes the caller's rating. Returns the bar with fresh aggregates.
    func clearRating(barId: UUID) async throws(BarServiceError) -> Bar
    /// The caller's rating for a bar, or nil.
    func myRating(barId: UUID) async throws(BarServiceError) -> Int?
    /// Every bar the caller rated (their own `bar_ratings` rows), for the star on map pins (phase 11).
    func myRatedBarIds() async throws(BarServiceError) -> Set<UUID>
    /// Rated bars near a point, best weighted rating first.
    func bestNearby(lat: Double, lng: Double, radiusM: Double) async throws(BarServiceError) -> [RatedBar]
    /// Bars whose name contains `name` (case-insensitive), at most 20, for pickers when the bar isn't nearby.
    func searchBars(name: String) async throws(BarServiceError) -> [Bar]
    /// Crowns held by you or a crew mate (`my_crown_pins`), for the map pins.
    func crownPins() async throws(BarServiceError) -> [CrownPin]
    /// Who holds a bar's crown, or nil when nobody has scored there (`bar_crown`).
    func crown(barId: UUID) async throws(BarServiceError) -> BarCrown?
    /// Sets whether a bar has a terrace or shows football; nil means "not sure". Any signed-in user.
    func setFeature(_ feature: BarFeature, of barId: UUID, to value: Bool?) async throws(BarServiceError) -> Bar
    /// Google Places photos of the bar (`bar-photos`), at most 6. Empty when there are none, the monthly cap is
    /// reached or the key isn't set; the gallery then shows Apple's street view alone.
    func googlePhotos(barId: UUID) async throws(BarServiceError) -> [BarPhoto]
    /// One of those photos. Each call can cost a paid Google call, so the gallery asks only for photos in view.
    func googlePhoto(_ photo: BarPhoto) async throws(BarServiceError) -> UIImage
    /// Your favourite bars' ids (`bar_favorites`, private to you).
    func favoriteBarIds() async throws(BarServiceError) -> Set<UUID>
    /// Adds or removes a favourite. Idempotent.
    func setFavorite(barId: UUID, _ isFavorite: Bool) async throws(BarServiceError)
    /// "Doesn't serve stout" (feedback round 5): Claude checks the bar, a founder decides. Idempotent per person.
    func reportBar(barId: UUID, note: String?) async throws(BarServiceError)
    /// How your suggestions and reports turned out, once each (feedback round 6).
    func mapTipNotices() async throws(BarServiceError) -> [MapTipNotice]
    func markMapTipNoticesSeen(_ ids: [UUID]) async throws(BarServiceError)
    /// Confirmed tips (anyone who may see the profile), and on your own your strikes.
    func mapTipSummary(userId: UUID) async throws(BarServiceError) -> MapTipSummary
}

final class LiveBarService: BarService {
    private let client: SupabaseClient
    /// Per app session only: Google's terms don't allow keeping their photos.
    private var photoLists: [UUID: [BarPhoto]] = [:]
    private let photoImages = NSCache<NSString, UIImage>()

    /// Same as the dedupe radius inside `add_bar`.
    private static let dedupeRadiusM: Double = 30

    init(client: SupabaseClient) {
        self.client = client
    }

    func barsInBounds(_ bounds: MapBounds) async throws(BarServiceError) -> [Bar] {
        do {
            return try await client
                .rpc("bars_in_bounds", params: BoundsParams(bounds))
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    /// The columns `Bar` decodes, so the map's full copy stays small.
    private static let barColumns = "id,name,address,lat,lng,status,confirmed_at,created_by,created_at,source,"
        + "rating_count,rating_avg,has_terrace,shows_football,serves_food,has_live_music,pending_review,opening_hours"
    /// PostgREST's max rows per request on Supabase.
    private static let barPageSize = 1000

    func allBars() async throws(BarServiceError) -> [Bar] {
        var all: [Bar] = []
        do {
            while true {
                let page: [Bar] = try await client
                    .from("bars")
                    .select(Self.barColumns)
                    .order("id")
                    .range(from: all.count, to: all.count + Self.barPageSize - 1)
                    .execute()
                    .value
                all += page
                if page.count < Self.barPageSize { return all }
            }
        } catch {
            throw Self.map(error)
        }
    }

    func requestBarCells(_ bounds: MapBounds) async throws(BarServiceError) -> BarCellSummary {
        do {
            return try await client
                .rpc("request_bar_cells", params: BoundsParams(bounds))
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func nearestBars(lat: Double, lng: Double, radiusM: Double, maxResults: Int) async throws(BarServiceError) -> [NearbyBar] {
        do {
            return try await client
                .rpc("nearest_bars", params: NearestParams(lat: lat, lng: lng, radiusM: radiusM, maxResults: maxResults))
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func addBar(_ bar: NewBar) async throws(BarServiceError) -> AddBarResult {
        // `add_bar` returns the existing bar on a duplicate without saying so. Whatever was within the
        // dedupe radius before the call is what it could have matched.
        let before = try await nearestBars(lat: bar.lat, lng: bar.lng, radiusM: Self.dedupeRadiusM, maxResults: 50)
        do {
            let returned: Bar = try await client
                .rpc("add_bar", params: bar)
                .execute()
                .value
            return before.contains { $0.id == returned.id } ? .alreadyOnMap(returned) : .added(returned)
        } catch {
            throw Self.map(error)
        }
    }

    func crewHighlights(barId: UUID) async throws(BarServiceError) -> [CrewHighlight] {
        do {
            return try await client
                .rpc("bar_crew_highlights", params: BarIDParams(barId: barId))
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    /// Places a stout could be poured: Dutch brown cafés are often filed as cafés, and music venues and hotels have bars.
    private static let suggestableCategories: [MKPointOfInterestCategory] = [
        .nightlife, .restaurant, .brewery, .cafe, .musicVenue, .hotel, .winery, .distillery,
    ]

    func searchPlaces(query: String, region: MKCoordinateRegion) async throws(BarServiceError) -> [PlaceResult] {
        // Bar-like places first; when Apple files the place under something else, any place with that name.
        let places = try await Self.places(matching: query, in: region, filter: MKPointOfInterestFilter(including: Self.suggestableCategories))
        if !places.isEmpty { return places }
        return try await Self.places(matching: query, in: region, filter: nil)
    }

    private static func places(matching query: String, in region: MKCoordinateRegion, filter: MKPointOfInterestFilter?) async throws(BarServiceError) -> [PlaceResult] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = region
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = filter
        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems.compactMap(PlaceResult.init(mapItem:))
        } catch let error as MKError where error.code == .placemarkNotFound {
            // MapKit reports "no results" as an error.
            return []
        } catch {
            let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
            throw underlying?.domain == NSURLErrorDomain ? .network : .searchFailed
        }
    }

    func nearbyPlaces(around coordinate: CLLocationCoordinate2D, radiusM: Double) async throws(BarServiceError) -> [PlaceResult] {
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: radiusM)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.nightlife])
        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems.compactMap(PlaceResult.init(mapItem:))
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        } catch {
            let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
            throw underlying?.domain == NSURLErrorDomain ? .network : .searchFailed
        }
    }

    func rateBar(id: UUID, rating: Int) async throws(BarServiceError) -> Bar {
        do {
            return try await client.rpc("rate_bar", params: RateParams(barId: id, rating: rating)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func crownPins() async throws(BarServiceError) -> [CrownPin] {
        do {
            return try await client.rpc("my_crown_pins").execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func favoriteBarIds() async throws(BarServiceError) -> Set<UUID> {
        do {
            let rows: [FavoriteRow] = try await client.from("bar_favorites").select("bar_id").execute().value
            return Set(rows.map(\.barId))
        } catch {
            throw Self.map(error)
        }
    }

    func myRatedBarIds() async throws(BarServiceError) -> Set<UUID> {
        do {
            // RLS shows only the caller's own ratings.
            let rows: [FavoriteRow] = try await client.from("bar_ratings").select("bar_id").limit(5_000).execute().value
            return Set(rows.map(\.barId))
        } catch {
            throw Self.map(error)
        }
    }

    func setFavorite(barId: UUID, _ isFavorite: Bool) async throws(BarServiceError) {
        do {
            if isFavorite {
                // user_id defaults to the caller on the server; a second add is ignored.
                try await client.from("bar_favorites")
                    .upsert(FavoriteRow(barId: barId), onConflict: "user_id,bar_id", ignoreDuplicates: true)
                    .execute()
            } else {
                // RLS limits the delete to your own row.
                try await client.from("bar_favorites").delete().eq("bar_id", value: barId).execute()
            }
        } catch {
            throw Self.map(error)
        }
    }

    func reportBar(barId: UUID, note: String?) async throws(BarServiceError) {
        do {
            try await client.rpc("report_bar", params: ReportBarParams(barId: barId, note: note)).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func mapTipNotices() async throws(BarServiceError) -> [MapTipNotice] {
        do {
            return try await client.rpc("my_map_tip_notices").execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func markMapTipNoticesSeen(_ ids: [UUID]) async throws(BarServiceError) {
        guard !ids.isEmpty else { return }
        do {
            try await client.rpc("mark_map_tip_notices_seen", params: ["ids": ids]).execute()
        } catch {
            throw Self.map(error)
        }
    }

    func mapTipSummary(userId: UUID) async throws(BarServiceError) -> MapTipSummary {
        do {
            let rows: [MapTipSummary] = try await client.rpc("map_tip_summary", params: ["user_id": userId]).execute().value
            return rows.first ?? MapTipSummary(confirmed: 0, strikes: 0, lockedUntil: nil)
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct ReportBarParams: Encodable, Sendable {
        let barId: UUID
        let note: String?
        enum CodingKeys: String, CodingKey {
            case barId = "bar_id"
            case note
        }
    }

    private nonisolated struct FavoriteRow: Codable, Sendable {
        let barId: UUID

        enum CodingKeys: String, CodingKey {
            case barId = "bar_id"
        }
    }

    func crown(barId: UUID) async throws(BarServiceError) -> BarCrown? {
        do {
            let rows: [BarCrown] = try await client.rpc("bar_crown", params: ["for_bar": barId]).execute().value
            return rows.first
        } catch {
            throw Self.map(error)
        }
    }

    func setFeature(_ feature: BarFeature, of barId: UUID, to value: Bool?) async throws(BarServiceError) -> Bar {
        do {
            let params = FeatureParams(barId: barId, feature: feature.rawValue, value: value)
            return try await client.rpc("set_bar_feature", params: params).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct FeatureParams: Encodable, Sendable {
        let barId: UUID
        let feature: String
        let value: Bool?

        enum CodingKeys: String, CodingKey {
            case barId = "bar_id"
            case feature
            case value
        }

        // Encodes a nil value as JSON null; the synthesized encoder would leave the key out.
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(barId, forKey: .barId)
            try container.encode(feature, forKey: .feature)
            try container.encode(value, forKey: .value)
        }
    }

    func clearRating(barId: UUID) async throws(BarServiceError) -> Bar {
        do {
            return try await client.rpc("clear_bar_rating", params: BarIDParams(barId: barId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func myRating(barId: UUID) async throws(BarServiceError) -> Int? {
        do {
            return try await client.rpc("my_bar_rating", params: BarIDParams(barId: barId)).execute().value
        } catch {
            throw Self.map(error)
        }
    }

    func bestNearby(lat: Double, lng: Double, radiusM: Double) async throws(BarServiceError) -> [RatedBar] {
        do {
            return try await client
                .rpc("best_bars_nearby", params: BestNearbyParams(lat: lat, lng: lng, radiusM: radiusM, maxResults: 20))
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    func searchBars(name: String) async throws(BarServiceError) -> [Bar] {
        // `%` and `_` are wildcards in ilike; a bar name rarely needs them, so drop them rather than escape.
        let term = name.trimmingCharacters(in: .whitespacesAndNewlines).filter { $0 != "%" && $0 != "_" }
        guard !term.isEmpty else { return [] }
        do {
            return try await client.from("bars")
                .select()
                .ilike("name", pattern: "%\(term)%")
                .order("name")
                .limit(20)
                .execute()
                .value
        } catch {
            throw Self.map(error)
        }
    }

    private nonisolated struct RateParams: Encodable, Sendable {
        let barId: UUID
        let rating: Int

        enum CodingKeys: String, CodingKey {
            case barId = "bar_id"
            case rating
        }
    }

    private nonisolated struct BestNearbyParams: Encodable, Sendable {
        let lat: Double
        let lng: Double
        let radiusM: Double
        let maxResults: Int

        enum CodingKeys: String, CodingKey {
            case lat
            case lng
            case radiusM = "radius_m"
            case maxResults = "max_results"
        }
    }

    private nonisolated struct BoundsParams: Encodable, Sendable {
        let minLat: Double
        let minLng: Double
        let maxLat: Double
        let maxLng: Double

        init(_ bounds: MapBounds) {
            minLat = bounds.minLat
            minLng = bounds.minLng
            maxLat = bounds.maxLat
            maxLng = bounds.maxLng
        }

        enum CodingKeys: String, CodingKey {
            case minLat = "min_lat"
            case minLng = "min_lng"
            case maxLat = "max_lat"
            case maxLng = "max_lng"
        }
    }

    private nonisolated struct NearestParams: Encodable, Sendable {
        let lat: Double
        let lng: Double
        let radiusM: Double
        let maxResults: Int

        enum CodingKeys: String, CodingKey {
            case lat
            case lng
            case radiusM = "radius_m"
            case maxResults = "max_results"
        }
    }

    private nonisolated struct BarIDParams: Encodable, Sendable {
        let barId: UUID

        enum CodingKeys: String, CodingKey {
            case barId = "bar_id"
        }
    }

    private static func map(_ error: any Error) -> BarServiceError {
        if error is URLError { return .network }
        if let postgrest = error as? PostgrestError {
            switch postgrest.message {
            case "profile_required": return .profileRequired
            case "invalid_bar_name", "invalid_coordinates", "invalid_rating", "invalid_feature", "bar_not_found", "not_found": return .invalid
            case "rate_limited": return .rateLimited
            case "tips_locked": return .tipsLocked
            default: return .unknown(postgrest.message)
            }
        }
        return .unknown(error.localizedDescription)
    }
}

// MARK: Google photos

extension LiveBarService {
    private nonisolated struct PhotoListRequest: Encodable, Sendable {
        let barId: UUID
        /// Phase 10: our own photos (added in the founders portal) come first. Older builds don't send it.
        let includeUploads = true
        enum CodingKeys: String, CodingKey {
            case barId = "bar_id"
            case includeUploads = "include_uploads"
        }
    }

    private nonisolated struct PhotoListResponse: Decodable, Sendable {
        let photos: [BarPhoto]
        enum CodingKeys: String, CodingKey { case photos }
    }

    private nonisolated struct PhotoRequest: Encodable, Sendable {
        let photoName: String
        enum CodingKeys: String, CodingKey { case photoName = "photo_name" }
    }

    private nonisolated struct PhotoResponse: Decodable, Sendable {
        let uri: URL
        enum CodingKeys: String, CodingKey { case uri }
    }

    func googlePhotos(barId: UUID) async throws(BarServiceError) -> [BarPhoto] {
        if let cached = photoLists[barId] { return cached }
        do {
            let response: PhotoListResponse = try await client.functions.invoke(
                "bar-photos", options: FunctionInvokeOptions(body: PhotoListRequest(barId: barId))
            )
            photoLists[barId] = response.photos
            return response.photos
        } catch {
            throw Self.photoError(error)
        }
    }

    func googlePhoto(_ photo: BarPhoto) async throws(BarServiceError) -> UIImage {
        if let cached = photoImages.object(forKey: photo.name as NSString) { return cached }
        do {
            let response: PhotoResponse = try await client.functions.invoke(
                "bar-photos", options: FunctionInvokeOptions(body: PhotoRequest(photoName: photo.name))
            )
            let (data, http) = try await URLSession.shared.data(from: response.uri)
            guard (http as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else {
                throw BarServiceError.unknown("Couldn't load that photo.")
            }
            photoImages.setObject(image, forKey: photo.name as NSString)
            return image
        } catch {
            throw Self.photoError(error)
        }
    }

    private static func photoError(_ error: any Error) -> BarServiceError {
        if let error = error as? BarServiceError { return error }
        if error is URLError { return .network }
        return .unknown("Couldn't load the photos.")
    }
}

private extension PlaceResult {
    init?(mapItem: MKMapItem) {
        guard let name = mapItem.name, !name.isEmpty else { return nil }
        let coordinate = mapItem.location.coordinate
        self.init(
            id: mapItem.identifier?.rawValue ?? "\(name)@\(coordinate.latitude),\(coordinate.longitude)",
            name: name,
            address: mapItem.address?.shortAddress ?? mapItem.address?.fullAddress,
            lat: coordinate.latitude,
            lng: coordinate.longitude,
            country: mapItem.addressRepresentations?.region?.identifier
        )
    }
}

/// For previews and tests. Keeps bars in memory and dedupes like `add_bar`.
final class MockBarService: BarService {
    var bars: [Bar]
    var highlights: [UUID: [CrewHighlight]]
    var places: [PlaceResult]
    /// The signed-in mock user's ratings, by bar.
    var myRatings: [UUID: Int]
    var latency: Duration
    var failure: BarServiceError?
    /// How many `requestBarCells` calls report the view as pending before it's done. `Int.max` stays pending.
    var cellLookups: Int
    /// Bars that "arrive" when the pending lookup finishes.
    var importedBars: [Bar]
    /// Report every cell as outside the region.
    var outsideRegion: Bool

    init(
        bars: [Bar] = Bar.samples,
        highlights: [UUID: [CrewHighlight]] = [Bar.samples[0].id: CrewHighlight.samples],
        places: [PlaceResult] = PlaceResult.samples,
        myRatings: [UUID: Int] = [:],
        latency: Duration = .milliseconds(400),
        failure: BarServiceError? = nil,
        cellLookups: Int = 0,
        importedBars: [Bar] = [],
        outsideRegion: Bool = false
    ) {
        self.cellLookups = cellLookups
        self.importedBars = importedBars
        self.outsideRegion = outsideRegion
        self.bars = bars
        self.highlights = highlights
        self.places = places
        self.myRatings = myRatings
        self.latency = latency
        self.failure = failure
    }

    func barsInBounds(_ bounds: MapBounds) async throws(BarServiceError) -> [Bar] {
        try await simulate()
        return bars.filter { bounds.contains($0.coordinate) }
    }

    func allBars() async throws(BarServiceError) -> [Bar] {
        try await simulate()
        return bars
    }

    func requestBarCells(_ bounds: MapBounds) async throws(BarServiceError) -> BarCellSummary {
        try await simulate()
        if outsideRegion { return BarCellSummary(cells: 1, outside: 1) }
        if cellLookups > 0 {
            cellLookups -= 1
            if cellLookups == 0 { bars += importedBars }
            return BarCellSummary(cells: 1, pending: 1)
        }
        return BarCellSummary(cells: 1, done: 1)
    }

    func nearestBars(lat: Double, lng: Double, radiusM: Double, maxResults: Int) async throws(BarServiceError) -> [NearbyBar] {
        try await simulate()
        let origin = CLLocation(latitude: lat, longitude: lng)
        return bars
            .map { NearbyBar(bar: $0, distanceM: origin.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng))) }
            .filter { $0.distanceM <= radiusM }
            .sorted { $0.distanceM < $1.distanceM }
            .prefix(maxResults)
            .map(\.self)
    }

    func addBar(_ new: NewBar) async throws(BarServiceError) -> AddBarResult {
        try await simulate()
        let origin = CLLocation(latitude: new.lat, longitude: new.lng)
        if let existing = bars.first(where: {
            $0.name.lowercased() == new.name.lowercased()
                && origin.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) <= 30
        }) {
            return .alreadyOnMap(existing)
        }
        let bar = Bar(
            id: UUID(), name: new.name, address: new.address, lat: new.lat, lng: new.lng,
            status: .unconfirmed, confirmedAt: nil, createdBy: Profile.sample.id, createdAt: .now, pendingReview: true
        )
        bars.append(bar)
        return .added(bar)
    }

    func crewHighlights(barId: UUID) async throws(BarServiceError) -> [CrewHighlight] {
        try await simulate()
        return highlights[barId] ?? []
    }

    func searchPlaces(query: String, region: MKCoordinateRegion) async throws(BarServiceError) -> [PlaceResult] {
        try await simulate()
        let query = query.lowercased()
        return places.filter { $0.name.lowercased().contains(query) || ($0.address?.lowercased().contains(query) ?? false) }
    }

    func nearbyPlaces(around coordinate: CLLocationCoordinate2D, radiusM: Double) async throws(BarServiceError) -> [PlaceResult] {
        try await simulate()
        let origin = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return places.filter { origin.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) <= radiusM }
    }

    func rateBar(id: UUID, rating: Int) async throws(BarServiceError) -> Bar {
        try await simulate()
        guard let index = bars.firstIndex(where: { $0.id == id }) else { throw .invalid }
        var bar = bars[index]
        let count = bar.ratingCount ?? 0
        let total = (bar.ratingAvg ?? 0) * Double(count) - Double(myRatings[id] ?? 0)
        let newCount = myRatings[id] == nil ? count + 1 : count
        bar.ratingCount = newCount
        bar.ratingAvg = ((total + Double(rating)) / Double(newCount) * 10).rounded() / 10
        myRatings[id] = rating
        bars[index] = bar
        return bar
    }

    func clearRating(barId: UUID) async throws(BarServiceError) -> Bar {
        try await simulate()
        guard let index = bars.firstIndex(where: { $0.id == barId }) else { throw .invalid }
        var bar = bars[index]
        if let mine = myRatings.removeValue(forKey: barId), let count = bar.ratingCount, count > 0 {
            let remaining = count - 1
            bar.ratingCount = remaining
            bar.ratingAvg = remaining == 0 ? nil : (((bar.ratingAvg ?? 0) * Double(count) - Double(mine)) / Double(remaining) * 10).rounded() / 10
        }
        bars[index] = bar
        return bar
    }

    var crowns: [CrownPin] = [CrownPin(barId: Bar.samples[0].id, holderId: Profile.sample.id, isMe: true, avatarColor: .clay, score: 98)]

    func crownPins() async throws(BarServiceError) -> [CrownPin] {
        try await simulate()
        return crowns
    }

    /// The mock user's favourites: the first sample bar.
    var favorites: Set<UUID> = [Bar.samples[0].id]

    func favoriteBarIds() async throws(BarServiceError) -> Set<UUID> {
        try await simulate()
        return favorites
    }

    func setFavorite(barId: UUID, _ isFavorite: Bool) async throws(BarServiceError) {
        try await simulate()
        if isFavorite { favorites.insert(barId) } else { favorites.remove(barId) }
    }

    /// Bars the mock user reported, with their note.
    var reported: [UUID: String?] = [:]

    func reportBar(barId: UUID, note: String?) async throws(BarServiceError) {
        try await simulate()
        reported[barId] = note
    }

    var tipNotices: [MapTipNotice] = []
    var tipSummary = MapTipSummary(confirmed: 2, strikes: 0, lockedUntil: nil)

    func mapTipNotices() async throws(BarServiceError) -> [MapTipNotice] {
        try await simulate()
        return tipNotices
    }

    func markMapTipNoticesSeen(_ ids: [UUID]) async throws(BarServiceError) {
        try await simulate()
        tipNotices.removeAll { ids.contains($0.id) }
    }

    func mapTipSummary(userId: UUID) async throws(BarServiceError) -> MapTipSummary {
        try await simulate()
        return tipSummary
    }

    func crown(barId: UUID) async throws(BarServiceError) -> BarCrown? {
        try await simulate()
        if let pin = crowns.first(where: { $0.barId == barId }) {
            return BarCrown(
                score: pin.score, heldSince: .now.addingTimeInterval(-86_400 * 3), isMe: pin.isMe, holderId: pin.holderId,
                displayName: pin.isMe ? Profile.sample.displayName : nil, avatarColor: pin.avatarColor
            )
        }
        return nil
    }

    func setFeature(_ feature: BarFeature, of barId: UUID, to value: Bool?) async throws(BarServiceError) -> Bar {
        try await simulate()
        guard let index = bars.firstIndex(where: { $0.id == barId }) else { throw .invalid }
        switch feature {
        case .terrace: bars[index].hasTerrace = value
        case .football: bars[index].showsFootball = value
        case .food: bars[index].servesFood = value
        case .liveMusic: bars[index].hasLiveMusic = value
        }
        return bars[index]
    }

    func myRating(barId: UUID) async throws(BarServiceError) -> Int? {
        try await simulate()
        return myRatings[barId]
    }

    func myRatedBarIds() async throws(BarServiceError) -> Set<UUID> {
        try await simulate()
        return Set(myRatings.keys)
    }

    func bestNearby(lat: Double, lng: Double, radiusM: Double) async throws(BarServiceError) -> [RatedBar] {
        try await simulate()
        let origin = CLLocation(latitude: lat, longitude: lng)
        return bars
            .compactMap { bar -> RatedBar? in
                guard let count = bar.ratingCount, count > 0, let avg = bar.ratingAvg else { return nil }
                let distance = origin.distance(from: CLLocation(latitude: bar.lat, longitude: bar.lng))
                guard distance <= radiusM else { return nil }
                let weighted = Double(count) / Double(count + 3) * avg + 3 / Double(count + 3) * 6
                return RatedBar(bar: bar, distanceM: distance, weightedRating: weighted)
            }
            .sorted { $0.weightedRating > $1.weightedRating }
    }

    func searchBars(name: String) async throws(BarServiceError) -> [Bar] {
        try await simulate()
        let term = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        return bars.filter { $0.name.localizedCaseInsensitiveContains(term) }.sorted { $0.name < $1.name }
    }

    private func simulate() async throws(BarServiceError) {
        try? await Task.sleep(for: latency)
        if let failure { throw failure }
    }
}

extension PlaceResult {
    static let samples: [PlaceResult] = [
        PlaceResult(id: "tara", name: "The Tara", address: "Rusland 2", lat: 52.3699, lng: 4.8971),
        PlaceResult(id: "temple", name: "Temple Bar", address: "Rembrandtplein 32", lat: 52.3660, lng: 4.8963),
        PlaceResult(id: "shamrock", name: "The Shamrock", address: "Lange Leidsedwarsstraat 82", lat: 52.3628, lng: 4.8845),
        PlaceResult(id: "brouwerij", name: "Brouwerij 't IJ", address: "Funenkade 7", lat: 52.3667, lng: 4.9264),
    ]
}

extension MockBarService {
    func googlePhotos(barId: UUID) async throws(BarServiceError) -> [BarPhoto] {
        try await simulate()
        return BarPhoto.samples
    }

    func googlePhoto(_ photo: BarPhoto) async throws(BarServiceError) -> UIImage {
        try await simulate()
        return MockPhotoService.placeholder(seed: photo.name, wide: true)
    }
}
