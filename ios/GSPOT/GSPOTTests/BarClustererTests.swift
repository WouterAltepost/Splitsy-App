import CoreLocation
import MapKit
import Testing
@testable import GSPOT

@MainActor
struct BarClustererTests {
    private func bar(_ name: String, _ lat: Double, _ lng: Double) -> Bar {
        Bar(
            id: UUID(), name: name, address: nil, lat: lat, lng: lng,
            status: .unconfirmed, confirmedAt: nil, createdBy: nil, createdAt: .now
        )
    }

    /// Around Dam square: three bars within ~100 m, one ~2 km away.
    private var bars: [Bar] {
        [
            bar("A", 52.3731, 4.8926),
            bar("B", 52.3735, 4.8932),
            bar("C", 52.3728, 4.8920),
            bar("Far", 52.3550, 4.8900),
        ]
    }

    private func region(span: CLLocationDegrees) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.365, longitude: 4.89),
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
        )
    }

    private func clusters(_ items: [MapItem]) -> [BarCluster] {
        items.compactMap { if case .cluster(let cluster) = $0 { cluster } else { nil } }
    }

    @Test func zoomedOutGroupsNearbyBars() {
        let items = BarClusterer.items(for: bars, region: region(span: 0.08), mapWidth: 400)
        #expect(items.count == 2)
        #expect(clusters(items).first?.bars.map(\.name).sorted() == ["A", "B", "C"])
    }

    @Test func streetLevelShowsEveryBarInView() {
        // Zoomed in on Dam square: A, B and C each get a pin; "Far" (2 km south) is off-screen.
        let dam = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.3731, longitude: 4.8926),
            span: MKCoordinateSpan(latitudeDelta: 0.003, longitudeDelta: 0.003)
        )
        let items = BarClusterer.items(for: bars, region: dam, mapWidth: 400)
        #expect(items.count == 3)
        #expect(clusters(items).isEmpty)
    }

    @Test func selectedBarKeepsItsOwnPin() {
        let all = bars
        let selected = all[0]
        let items = BarClusterer.items(for: all, region: region(span: 0.08), mapWidth: 400, excluding: selected.id)
        #expect(items.contains(.bar(selected)))
        #expect(clusters(items).first?.bars.contains(selected) == false)
    }

    @Test func panningDoesNotRegroup() {
        let all = bars
        var moved = region(span: 0.08)
        let before = BarClusterer.items(for: all, region: moved, mapWidth: 400).map(\.id).sorted()
        moved.center.longitude += 0.01
        let after = BarClusterer.items(for: all, region: moved, mapWidth: 400).map(\.id).sorted()
        #expect(before == after)
    }

    @Test func clusterRegionContainsItsBars() {
        let cluster = clusters(BarClusterer.items(for: bars, region: region(span: 0.08), mapWidth: 400))[0]
        let region = cluster.region
        for bar in cluster.bars {
            #expect(abs(bar.lat - region.center.latitude) <= region.span.latitudeDelta / 2)
            #expect(abs(bar.lng - region.center.longitude) <= region.span.longitudeDelta / 2)
        }
    }

    @Test func barsFarOutsideTheViewAreLeftOut() {
        let madrid = bar("Madrid", 40.4168, -3.7038)
        let items = BarClusterer.items(for: bars + [madrid], region: region(span: 0.08), mapWidth: 400)
        #expect(!items.contains(.bar(madrid)))
        #expect(items.count == 2)
    }

    @Test func selectedBarStaysEvenOutsideTheView() {
        let madrid = bar("Madrid", 40.4168, -3.7038)
        let items = BarClusterer.items(for: bars + [madrid], region: region(span: 0.08), mapWidth: 400, excluding: madrid.id)
        #expect(items.contains(.bar(madrid)))
    }

    @Test func clusterIdStaysShort() {
        let many = (0..<500).map { bar("Bar \($0)", 52.3731 + Double($0) * 0.000001, 4.8926) }
        let cluster = clusters(BarClusterer.items(for: many, region: region(span: 0.08), mapWidth: 400))[0]
        #expect(cluster.bars.count == 500)
        #expect(cluster.id.count < 64)
    }

    @Test func withoutARegionNothingIsDrawn() {
        #expect(BarClusterer.items(for: bars, region: nil, mapWidth: 400).isEmpty)
    }

    @Test func withoutAWidthNothingClusters() {
        #expect(clusters(BarClusterer.items(for: bars, region: region(span: 0.08), mapWidth: 0)).isEmpty)
    }
}
