import CoreLocation
import Foundation

/// Chooses the heading shown for a vehicle. The backend bearing is trusted; the on-device
/// fallback only applies after a real move, otherwise the last good heading is kept.
enum VehicleHeading {
    /// Smaller moves are GPS jitter and give a meaningless direction.
    static let minMoveMeters: Double = 20

    static func normalized(_ degrees: Double?) -> Double? {
        guard let degrees, degrees.isFinite else { return nil }
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// Returns the heading to show, or nil when there is no trustworthy one (no arrow).
    static func resolve(
        backendBearing: Double?,
        lastGood: Double?,
        from old: CLLocationCoordinate2D?,
        to new: CLLocationCoordinate2D
    ) -> Double? {
        if let bearing = normalized(backendBearing) { return bearing }
        if let old, distance(from: old, to: new) >= minMoveMeters {
            return bearing(from: old, to: new)
        }
        return normalized(lastGood)
    }

    static func distance(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let x = sin(dLon) * cos(lat2)
        let y = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Compass name for VoiceOver ("north-east").
    static func compassName(_ degrees: Double) -> String {
        let names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
        let index = Int(((normalized(degrees) ?? 0) + 22.5) / 45) % 8
        return names[index]
    }
}
