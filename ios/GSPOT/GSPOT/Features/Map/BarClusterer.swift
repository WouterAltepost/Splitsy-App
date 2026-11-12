import MapKit

/// Bars close together on screen, shown as one count bubble when the map is zoomed out.
nonisolated struct BarCluster: Hashable, Identifiable, Sendable {
    let bars: [Bar]
    let coordinate: CLLocationCoordinate2D
    /// Stable while the members stay the same, so the bubble isn't rebuilt on every pan. A short fingerprint of
    /// the members, not their joined ids: a big city's cluster has a thousand bars.
    let id: String

    init(bars: [Bar], coordinate: CLLocationCoordinate2D) {
        self.bars = bars
        self.coordinate = coordinate
        let fingerprint = bars.reduce(0) { $0 ^ $1.id.hashValue }
        self.id = "cluster-\(fingerprint)-\(bars.count)"
    }

    /// The smallest region that shows every member, with room around the edges.
    var region: MKCoordinateRegion {
        let lats = bars.map(\.lat)
        let lngs = bars.map(\.lng)
        let minLat = lats.min() ?? coordinate.latitude, maxLat = lats.max() ?? coordinate.latitude
        let minLng = lngs.min() ?? coordinate.longitude, maxLng = lngs.max() ?? coordinate.longitude
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 2.2, BarClusterer.minimumSpan),
            longitudeDelta: max((maxLng - minLng) * 2.2, BarClusterer.minimumSpan)
        )
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: span
        )
    }

    static func == (lhs: BarCluster, rhs: BarCluster) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// One thing on the map: a single bar pin or a cluster bubble.
nonisolated enum MapItem: Hashable, Identifiable, Sendable {
    case bar(Bar)
    case cluster(BarCluster)

    var id: String {
        switch self {
        case .bar(let bar): bar.id.uuidString
        case .cluster(let cluster): cluster.id
        }
    }

    var coordinate: CLLocationCoordinate2D {
        switch self {
        case .bar(let bar): bar.coordinate
        case .cluster(let cluster): cluster.coordinate
        }
    }
}

/// Groups bars whose pins would overlap on screen, for the bars in and around the view only (the map holds
/// every bar in Europe; drawing or grouping all of them made every move stutter, 12 Nov 2026).
/// Grid-based in Web Mercator map points: each bar falls in a square the size of a pin at this zoom, so the
/// groups only depend on the zoom level (not on where the map is panned) and it's one pass over the bars.
nonisolated enum BarClusterer {
    /// Bars this far beyond the view (as a share of the view's size, on each side) are kept too, so pins near
    /// the edges are already there while panning.
    static let margin: Double = 0.5

    /// Pins closer than this on screen join a cluster. A bit more than a pin's width.
    static let clusterDistance: CGFloat = 48
    /// Zoomed in further than this (in degrees of latitude), every bar gets its own pin.
    static let streetLevelSpan: CLLocationDegrees = 0.004
    /// Tapping a cluster never zooms in further than this.
    static let minimumSpan: CLLocationDegrees = 0.0025

    /// - Parameters:
    ///   - region: What the map shows.
    ///   - mapWidth: The map's width in points.
    ///   - excluding: A bar that always gets its own pin (the selected one).
    static func items(for bars: [Bar], region: MKCoordinateRegion?, mapWidth: CGFloat, excluding: UUID? = nil) -> [MapItem] {
        // Until the map reports its first camera there's nothing to draw yet.
        guard let region else { return [] }
        let latPad = region.span.latitudeDelta * (0.5 + margin)
        let lngPad = region.span.longitudeDelta * (0.5 + margin)
        let nearby = bars.filter { bar in
            bar.id == excluding
                || (abs(bar.lat - region.center.latitude) <= latPad && abs(bar.lng - region.center.longitude) <= lngPad)
        }
        guard mapWidth > 0, region.span.latitudeDelta > streetLevelSpan else {
            return nearby.map(MapItem.bar)
        }

        // How many map points one screen point covers at this zoom.
        let west = MKMapPoint(CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude - region.span.longitudeDelta / 2))
        let east = MKMapPoint(CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude + region.span.longitudeDelta / 2))
        let pointsPerScreenPoint = abs(east.x - west.x) / Double(mapWidth)
        let threshold = Double(clusterDistance) * pointsPerScreenPoint
        guard threshold > 0 else { return nearby.map(MapItem.bar) }

        // One pass: each bar goes into the grid square it falls in.
        struct Square: Hashable { let x: Int, y: Int }
        var squares: [Square: [Bar]] = [:]
        var items: [MapItem] = []
        for bar in nearby {
            if bar.id == excluding {
                items.append(.bar(bar))
                continue
            }
            let point = MKMapPoint(bar.coordinate)
            squares[Square(x: Int((point.x / threshold).rounded(.down)), y: Int((point.y / threshold).rounded(.down))), default: []].append(bar)
        }

        // Sorted by id so the order (and SwiftUI's diff) is the same every time.
        for members in squares.values {
            if members.count == 1 {
                items.append(.bar(members[0]))
            } else {
                let sorted = members.sorted { $0.id.uuidString < $1.id.uuidString }
                let lat = sorted.reduce(0) { $0 + $1.lat } / Double(sorted.count)
                let lng = sorted.reduce(0) { $0 + $1.lng } / Double(sorted.count)
                items.append(.cluster(BarCluster(bars: sorted, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng))))
            }
        }
        return items.sorted { $0.id < $1.id }
    }
}
