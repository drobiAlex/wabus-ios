import Foundation
import Testing
@testable import WaBus

@MainActor
struct VehicleDecodingTests {
    private func json(extra: String = "") -> Data {
        Data("""
        {"key":"1-100-3","vehicleNumber":"1234","type":1,"line":"175","brigade":"3",
         "lat":52.2297,"lon":21.0122,"timestamp":"2026-12-18T10:00:00Z",
         "tileId":"14/8960/5120","updatedAt":"2026-12-18T10:00:05Z"\(extra)}
        """.utf8)
    }

    @Test func decodesWithoutBearingAndHeadsign() throws {
        let vehicle = try AppConfig.jsonDecoder.decode(Vehicle.self, from: json())
        #expect(vehicle.bearing == nil)
        #expect(vehicle.headsign == nil)
        #expect(vehicle.line == "175")
    }

    @Test func decodesBearingAndHeadsign() throws {
        let vehicle = try AppConfig.jsonDecoder.decode(
            Vehicle.self, from: json(extra: #","bearing":123.5,"headsign":"Okęcie""#))
        #expect(vehicle.bearing == 123.5)
        #expect(vehicle.headsign == "Okęcie")
    }

    @Test func decodesNullHeadsign() throws {
        let vehicle = try AppConfig.jsonDecoder.decode(
            Vehicle.self, from: json(extra: #","headsign":null"#))
        #expect(vehicle.headsign == nil)
    }
}
