import SwiftUI

/// Geometry of the vehicle marker: a circle plus, when the heading is known, a pointer made of the two tangent
/// lines from the circle to a tip in the bearing direction. One closed path (a map-pin / drop silhouette).
enum BadgeGeometry {
    static let radius: CGFloat = 17
    /// Tip distance from the centre as a multiple of the radius.
    static let tipFactor: CGFloat = 1.55
    static let tipRounding: CGFloat = 2

    /// Unit vector of `bearing` (degrees clockwise from north) in screen coordinates (y down).
    static func direction(bearing: Double) -> CGPoint {
        let rad = bearing * .pi / 180
        return CGPoint(x: CGFloat(sin(rad)), y: CGFloat(-cos(rad)))
    }

    /// Tip and the two tangent points, relative to the circle centre. Tangent points sit at +-acos(r/d)
    /// from the bearing axis, so the shape is symmetric about the axis.
    static func tangentPoints(bearing: Double, radius r: CGFloat, tipDistance d: CGFloat)
        -> (tip: CGPoint, first: CGPoint, second: CGPoint) {
        let u = direction(bearing: bearing)
        let phi = atan2(u.y, u.x)
        let alpha = acos(r / d)
        let t1 = CGPoint(x: r * cos(phi + alpha), y: r * sin(phi + alpha))
        let t2 = CGPoint(x: r * cos(phi - alpha), y: r * sin(phi - alpha))
        return (CGPoint(x: u.x * d, y: u.y * d), t1, t2)
    }

    /// Closed marker outline centred on `center`: a plain circle without a bearing, otherwise the drop shape
    /// with a slightly rounded tip.
    static func path(center: CGPoint, bearing: Double?, radius r: CGFloat = radius) -> Path {
        guard let bearing else { return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)) }
        let d = r * tipFactor
        let (tip, t1, t2) = tangentPoints(bearing: bearing, radius: r, tipDistance: d)
        let u = direction(bearing: bearing)
        let phi = atan2(u.y, u.x)
        let alpha = acos(r / d)

        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: center.x + p.x, y: center.y + p.y) }
        var path = Path()
        // Long way round the circle from the first tangent point to the second.
        let start = phi + alpha, end = phi + 2 * .pi - alpha
        let steps = 48
        for i in 0...steps {
            let a = start + (end - start) * CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        // Tangent line to the tip, rounded by a small quad curve at the tip.
        func toward(_ from: CGPoint, _ to: CGPoint, _ k: CGFloat) -> CGPoint {
            let dx = to.x - from.x, dy = to.y - from.y
            let len = max(hypot(dx, dy), 0.0001)
            return CGPoint(x: from.x + dx / len * k, y: from.y + dy / len * k)
        }
        let k = tipRounding * 1.5
        path.addLine(to: toward(at(t2), at(tip), hypot(tip.x - t2.x, tip.y - t2.y) - k))
        path.addQuadCurve(to: toward(at(t1), at(tip), hypot(tip.x - t1.x, tip.y - t1.y) - k), control: at(tip))
        path.closeSubpath()
        return path
    }
}
