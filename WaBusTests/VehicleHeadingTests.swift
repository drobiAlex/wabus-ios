import CoreLocation
import Testing
@testable import WaBus

@MainActor
struct VehicleHeadingTests {
    private let origin = CLLocationCoordinate2D(latitude: 52.2297, longitude: 21.0122)

    /// A point `meters` north of `origin` (1 degree of latitude is about 111,195 m).
    private func north(_ meters: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: origin.latitude + meters / 111_195, longitude: origin.longitude)
    }

    @Test func backendBearingWins() {
        let heading = VehicleHeading.resolve(backendBearing: 90, lastGood: 10, from: origin, to: north(100))
        #expect(heading == 90)
    }

    @Test func backendBearingIsNormalized() {
        #expect(VehicleHeading.resolve(backendBearing: 370, lastGood: nil, from: nil, to: origin) == 10)
        #expect(VehicleHeading.resolve(backendBearing: -90, lastGood: nil, from: nil, to: origin) == 270)
    }

    @Test func invalidBackendBearingIsIgnored() {
        #expect(VehicleHeading.resolve(backendBearing: .nan, lastGood: nil, from: nil, to: origin) == nil)
    }

    @Test func smallMoveKeepsLastGoodHeading() {
        let heading = VehicleHeading.resolve(backendBearing: nil, lastGood: 42, from: origin, to: north(10))
        #expect(heading == 42)
    }

    @Test func smallMoveWithoutHistoryShowsNoArrow() {
        #expect(VehicleHeading.resolve(backendBearing: nil, lastGood: nil, from: origin, to: north(10)) == nil)
    }

    @Test func realMoveComputesHeading() throws {
        let heading = try #require(
            VehicleHeading.resolve(backendBearing: nil, lastGood: 200, from: origin, to: north(30)))
        #expect(abs(heading) < 1 || abs(heading - 360) < 1)
    }

    @Test func firstSightingWithoutBearingShowsNoArrow() {
        #expect(VehicleHeading.resolve(backendBearing: nil, lastGood: nil, from: nil, to: origin) == nil)
    }

    @Test func compassNames() {
        #expect(VehicleHeading.compassName(0) == "north")
        #expect(VehicleHeading.compassName(92) == "east")
        #expect(VehicleHeading.compassName(359) == "north")
        #expect(VehicleHeading.compassName(225) == "south-west")
    }
}
