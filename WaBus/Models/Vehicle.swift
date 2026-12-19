import CoreLocation
import Foundation

struct Vehicle: Codable, Identifiable, Sendable {
    let key: String
    let vehicleNumber: String
    let type: VehicleType
    let line: String
    let brigade: String
    let lat: Double
    let lon: Double
    let timestamp: Date
    let tileId: String
    let updatedAt: Date
    /// Degrees clockwise from north. Absent from older backends and when unknown.
    let bearing: Double?
    /// Destination headsign of the trip. Optional: older backends do not send it.
    let headsign: String?

    var id: String { key }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Copy displayed at another position (route snapping).
    func moved(to coordinate: CLLocationCoordinate2D) -> Vehicle {
        Vehicle(key: key, vehicleNumber: vehicleNumber, type: type, line: line, brigade: brigade,
                lat: coordinate.latitude, lon: coordinate.longitude, timestamp: timestamp, tileId: tileId,
                updatedAt: updatedAt, bearing: bearing, headsign: headsign)
    }
}
