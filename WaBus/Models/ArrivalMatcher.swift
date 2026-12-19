import MapKit

/// Links scheduled arrivals at a stop to live vehicles. The backend gives live vehicles no trip id, only line,
/// brigade and headsign, so the match is geometric: same line and headsign, on the route shape, upstream of the stop.
enum ArrivalMatcher {
    static let maxLateralMeters = 60.0
    /// A vehicle this far past the stop (metres) still counts as arriving.
    static let pastToleranceMeters = 15.0

    static func normalize(_ headsign: String) -> String {
        headsign.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Vehicles of the arrival's line and headsign that have not yet passed `stop`, nearest (along the route) first.
    static func upstreamVehicles(
        stop: CLLocationCoordinate2D, headsign: String, vehicles: [Vehicle], shapes: [[CLLocationCoordinate2D]]
    ) -> [Vehicle] {
        let perMeter = MKMapPointsPerMeterAtLatitude(stop.latitude)
        let target = normalize(headsign)
        let stopPoint = MKMapPoint(stop)
        let lines = shapes.map { $0.map { MKMapPoint($0) } }
        var ranked: [(Vehicle, Double)] = []
        for v in vehicles {
            let vh = normalize(v.headsign ?? "")
            if !vh.isEmpty, vh != target { continue }
            let vp = MKMapPoint(v.coordinate)
            var best: Double?
            for line in lines {
                guard let s = RouteGeometry.alongDistance(of: stopPoint, on: line),
                      let c = RouteGeometry.alongDistance(of: vp, on: line),
                      s.lateral / perMeter <= maxLateralMeters, c.lateral / perMeter <= maxLateralMeters else { continue }
                let gap = (s.along - c.along) / perMeter
                if gap >= -pastToleranceMeters, best == nil || gap < best! { best = gap }
            }
            if let best { ranked.append((v, best)) }
        }
        return ranked.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Only the first (soonest) arrival of each line and headsign gets a live link: the nearest upstream vehicle.
    /// `arrivals` must be in time order. Returns vehicles keyed by `StopTime.id`.
    static func assign(
        arrivals: [StopTime], stop: CLLocationCoordinate2D,
        vehiclesByLine: [String: [Vehicle]], shapesByLine: [String: [[CLLocationCoordinate2D]]]
    ) -> [String: Vehicle] {
        var result: [String: Vehicle] = [:]
        var seen = Set<String>()
        for a in arrivals where seen.insert(a.line + "|" + normalize(a.headsign)).inserted {
            if let v = upstreamVehicles(
                stop: stop, headsign: a.headsign,
                vehicles: vehiclesByLine[a.line] ?? [], shapes: shapesByLine[a.line] ?? []
            ).first {
                result[a.id] = v
            }
        }
        return result
    }
}
