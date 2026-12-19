import MapKit
import Testing
@testable import WaBus

struct ArrivalMatcherTests {
    private let stop = CLLocationCoordinate2D(latitude: 52.2, longitude: 21.01)
    private let shape = [
        CLLocationCoordinate2D(latitude: 52.2, longitude: 21.00),
        CLLocationCoordinate2D(latitude: 52.2, longitude: 21.02),
    ]

    private func vehicle(_ key: String, lon: Double, lat: Double = 52.2, headsign: String? = "Hallera") -> Vehicle {
        Vehicle(key: key, vehicleNumber: key, type: .bus, line: "162", brigade: "1", lat: lat, lon: lon,
                timestamp: .now, tileId: "t", updatedAt: .now, bearing: nil, headsign: headsign)
    }

    @Test func upstreamVehicleMatchesDownstreamIgnored() {
        let r = ArrivalMatcher.upstreamVehicles(
            stop: stop, headsign: "Hallera",
            vehicles: [vehicle("down", lon: 21.015), vehicle("up", lon: 21.005)], shapes: [shape])
        #expect(r.map(\.key) == ["up"])
    }

    @Test func nearestUpstreamFirst() {
        let r = ArrivalMatcher.upstreamVehicles(
            stop: stop, headsign: "Hallera",
            vehicles: [vehicle("far", lon: 21.001), vehicle("near", lon: 21.008)], shapes: [shape])
        #expect(r.map(\.key) == ["near", "far"])
    }

    @Test func wrongDirectionIgnored() {
        let r = ArrivalMatcher.upstreamVehicles(
            stop: stop, headsign: "Hallera",
            vehicles: [vehicle("other", lon: 21.005, headsign: "Siekierki")], shapes: [shape])
        #expect(r.isEmpty)
    }

    @Test func offRouteVehicleIgnored() {
        let r = ArrivalMatcher.upstreamVehicles(
            stop: stop, headsign: "Hallera", vehicles: [vehicle("off", lon: 21.005, lat: 52.21)], shapes: [shape])
        #expect(r.isEmpty)
    }

    @Test func noVehicles() {
        #expect(ArrivalMatcher.upstreamVehicles(stop: stop, headsign: "Hallera", vehicles: [], shapes: [shape]).isEmpty)
    }
}
