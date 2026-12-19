import MapKit
import Testing
@testable import WaBus

struct RouteGeometryTests {
    private let line = [MKMapPoint(x: 0, y: 0), MKMapPoint(x: 100, y: 0), MKMapPoint(x: 100, y: 100)]

    @Test func pointBesideSegment() throws {
        let r = try #require(RouteGeometry.nearestPoint(to: MKMapPoint(x: 40, y: 7), on: line))
        #expect(abs(r.point.x - 40) < 1e-9 && abs(r.point.y) < 1e-9)
        #expect(abs(r.distance - 7) < 1e-9)
        #expect(r.direction.x == 1)
    }

    @Test func pointBeyondEndpointClamps() throws {
        let r = try #require(RouteGeometry.nearestPoint(to: MKMapPoint(x: -10, y: 0), on: line))
        #expect(r.point.x == 0 && r.point.y == 0)
        #expect(abs(r.distance - 10) < 1e-9)
    }

    @Test func pointOnLine() throws {
        let r = try #require(RouteGeometry.nearestPoint(to: MKMapPoint(x: 100, y: 60), on: line))
        #expect(r.distance < 1e-9)
        #expect(r.direction.y == 1)
    }

    @Test func connectorRanges() {
        let base = CLLocationCoordinate2D(latitude: 52.2, longitude: 21.0)
        let l = [base, CLLocationCoordinate2D(latitude: 52.2, longitude: 21.01)]
        func stop(metersNorth m: Double) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: 52.2 + m / 111_195, longitude: 21.005)
        }
        #expect(RouteGeometry.connector(to: stop(metersNorth: 1), lines: [l]) == nil)
        #expect(RouteGeometry.connector(to: stop(metersNorth: 20), lines: [l])?.count == 9)
        #expect(RouteGeometry.connector(to: stop(metersNorth: 100), lines: [l]) == nil)
    }
}

struct RouteSnapTests {
    // East-west street at lat 52.2; 1 m north is 1/111195 degrees.
    private let east = [CLLocationCoordinate2D(latitude: 52.2, longitude: 21.00), CLLocationCoordinate2D(latitude: 52.2, longitude: 21.02)]
    private let west = [CLLocationCoordinate2D(latitude: 52.2, longitude: 21.02), CLLocationCoordinate2D(latitude: 52.2, longitude: 21.00)]
    private func pos(northMeters m: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: 52.2 + m / 111_195, longitude: 21.01)
    }

    @Test func fortyMetresOffSnapsOnto() throws {
        let s = try #require(RouteGeometry.snap(pos(northMeters: 40), bearing: nil, lines: [east]))
        #expect(abs(s.coordinate.latitude - 52.2) < 1e-6)
        #expect(abs(s.heading - 90) < 0.01)
    }

    @Test func hundredMetresOffStaysRaw() {
        #expect(RouteGeometry.snap(pos(northMeters: 100), bearing: nil, lines: [east]) == nil)
    }

    @Test func oppositeShapesPickMatchingBearing() throws {
        let toWest = try #require(RouteGeometry.snap(pos(northMeters: 10), bearing: 270, lines: [east, west]))
        #expect(abs(toWest.heading - 270) < 0.01)
        let toEast = try #require(RouteGeometry.snap(pos(northMeters: 10), bearing: 80, lines: [west, east]))
        #expect(abs(toEast.heading - 90) < 0.01)
    }
}
