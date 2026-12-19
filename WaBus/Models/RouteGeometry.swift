import MapKit

/// Projection of stops onto a route polyline, used to draw short curved connectors from the line to its stops.
enum RouteGeometry {
    struct Projection {
        /// Nearest point on the polyline (map-point space).
        let point: MKMapPoint
        /// Unit direction of the segment it lies on, in travel order.
        let direction: CGPoint
        /// Map points between the query and `point`.
        let distance: Double
        /// Index of the segment the point lies on.
        let index: Int
    }

    /// Nearest point on `line` (at least two points) to `p`, per segment, clamped to segment ends.
    static func nearestPoint(to p: MKMapPoint, on line: [MKMapPoint]) -> Projection? {
        guard line.count >= 2 else { return nil }
        var best: Projection?
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            let abx = b.x - a.x, aby = b.y - a.y
            let len2 = abx * abx + aby * aby
            var t = len2 > 0 ? ((p.x - a.x) * abx + (p.y - a.y) * aby) / len2 : 0
            t = min(max(t, 0), 1)
            let q = MKMapPoint(x: a.x + abx * t, y: a.y + aby * t)
            let d = hypot(p.x - q.x, p.y - q.y)
            if best == nil || d < best!.distance {
                let len = len2.squareRoot()
                let dir = len > 0 ? CGPoint(x: abx / len, y: aby / len) : CGPoint(x: 1, y: 0)
                best = Projection(point: q, direction: dir, distance: d, index: i)
            }
        }
        return best
    }

    /// Distance along `line` (map points) from its start to the point nearest `p`, and how far `p` is from the line.
    static func alongDistance(of p: MKMapPoint, on line: [MKMapPoint]) -> (along: Double, lateral: Double)? {
        guard let pr = nearestPoint(to: p, on: line) else { return nil }
        var along = 0.0
        for i in 0..<pr.index { along += hypot(line[i + 1].x - line[i].x, line[i + 1].y - line[i].y) }
        along += hypot(pr.point.x - line[pr.index].x, pr.point.y - line[pr.index].y)
        return (along, pr.distance)
    }

    /// Curved connector from the line to `stop` as a sampled quadratic Bezier, or `nil` when the stop is already on
    /// the line (< `minMeters`) or implausibly far (> `maxMeters`).
    static func connector(
        to stop: CLLocationCoordinate2D, lines: [[CLLocationCoordinate2D]],
        minMeters: Double = 4, maxMeters: Double = 60
    ) -> [CLLocationCoordinate2D]? {
        let s = MKMapPoint(stop)
        let perMeter = MKMapPointsPerMeterAtLatitude(stop.latitude)
        var best: Projection?
        for line in lines {
            guard let pr = nearestPoint(to: s, on: line.map { MKMapPoint($0) }) else { continue }
            if best == nil || pr.distance < best!.distance { best = pr }
        }
        guard let best else { return nil }
        let meters = best.distance / perMeter
        guard meters > minMeters, meters <= maxMeters else { return nil }
        let q = best.point
        // Control point halfway, pushed along the travel direction so the connector leaves the line like a branch.
        let c = MKMapPoint(
            x: (q.x + s.x) / 2 + Double(best.direction.x) * best.distance * 0.35,
            y: (q.y + s.y) / 2 + Double(best.direction.y) * best.distance * 0.35
        )
        return (0...8).map { i in
            let t = Double(i) / 8, u = 1 - t
            return MKMapPoint(
                x: u * u * q.x + 2 * u * t * c.x + t * t * s.x,
                y: u * u * q.y + 2 * u * t * c.y + t * t * s.y
            ).coordinate
        }
    }

    struct Snap {
        let coordinate: CLLocationCoordinate2D
        /// Route heading at the snapped point, degrees clockwise from north, in the vehicle's travel direction.
        let heading: Double
    }

    /// Snaps a GPS position onto the nearest route polyline within `maxMeters`. With a known `bearing`, shapes whose
    /// heading at that point is more than 90 degrees off are skipped (opposite direction on the same street); if
    /// none agree, the nearest one is used with its heading flipped to match the bearing. Returns `nil` when too far.
    static func snap(
        _ position: CLLocationCoordinate2D, bearing: Double?, lines: [[CLLocationCoordinate2D]], maxMeters: Double = 60
    ) -> Snap? {
        let p = MKMapPoint(position)
        let perMeter = MKMapPointsPerMeterAtLatitude(position.latitude)
        var candidates: [(pr: Projection, heading: Double)] = []
        for line in lines {
            guard let pr = nearestPoint(to: p, on: line.map { MKMapPoint($0) }), pr.distance / perMeter <= maxMeters else { continue }
            var h = atan2(Double(pr.direction.x), -Double(pr.direction.y)) * 180 / .pi
            if h < 0 { h += 360 }
            candidates.append((pr, h))
        }
        guard !candidates.isEmpty else { return nil }
        func diff(_ a: Double, _ b: Double) -> Double {
            let d = abs(a - b).truncatingRemainder(dividingBy: 360)
            return d > 180 ? 360 - d : d
        }
        var pool = candidates
        if let bearing {
            let agreeing = candidates.filter { diff($0.heading, bearing) <= 90 }
            if !agreeing.isEmpty { pool = agreeing }
        }
        guard var best = pool.min(by: { $0.pr.distance < $1.pr.distance }) else { return nil }
        if let bearing, diff(best.heading, bearing) > 90 { best.heading = (best.heading + 180).truncatingRemainder(dividingBy: 360) }
        return Snap(coordinate: best.pr.point.coordinate, heading: best.heading)
    }
}
