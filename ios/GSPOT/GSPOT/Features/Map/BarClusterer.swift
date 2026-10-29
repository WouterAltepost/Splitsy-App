import MapKit

/// Bars close together on screen, shown as one count bubble when the map is zoomed out.
nonisolated struct BarCluster: Hashable, Identifiable, Sendable {
    let bars: [Bar]
    let coordinate: CLLocationCoordinate2D

    /// Stable while the members stay the same, so the bubble isn't rebuilt on every pan.
    var id: String { "cluster-" + bars.map(\.id.uuidString).joined(separator: "-") }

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

/// Groups bars whose pins would overlap on screen. Works in Web Mercator map points, so the result only
/// depends on the zoom level (not on where the map is panned), and pins don't regroup while you pan.
nonisolated enum BarClusterer {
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
        let sorted = bars.sorted { $0.id.uuidString < $1.id.uuidString }
        guard let region, mapWidth > 0, region.span.latitudeDelta > streetLevelSpan else {
            return sorted.map(MapItem.bar)
        }

        // How many map points one screen point covers at this zoom.
        let west = MKMapPoint(CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude - region.span.longitudeDelta / 2))
        let east = MKMapPoint(CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude + region.span.longitudeDelta / 2))
        let pointsPerScreenPoint = abs(east.x - west.x) / Double(mapWidth)
        let threshold = Double(clusterDistance) * pointsPerScreenPoint
        guard threshold > 0 else { return sorted.map(MapItem.bar) }

        // Greedy: each bar joins the first group whose seed is within the threshold, or seeds a new group.
        var groups: [(seed: MKMapPoint, bars: [Bar])] = []
        var singles: [Bar] = []
        for bar in sorted {
            if bar.id == excluding {
                singles.append(bar)
                continue
            }
            let point = MKMapPoint(bar.coordinate)
            if let index = groups.firstIndex(where: { abs($0.seed.x - point.x) < threshold && abs($0.seed.y - point.y) < threshold }) {
                groups[index].bars.append(bar)
            } else {
                groups.append((point, [bar]))
            }
        }

        var items = singles.map(MapItem.bar)
        for group in groups {
            if group.bars.count == 1 {
                items.append(.bar(group.bars[0]))
            } else {
                let lat = group.bars.map(\.lat).reduce(0, +) / Double(group.bars.count)
                let lng = group.bars.map(\.lng).reduce(0, +) / Double(group.bars.count)
                items.append(.cluster(BarCluster(bars: group.bars, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng))))
            }
        }
        return items
    }
}
