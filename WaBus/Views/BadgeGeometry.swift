import CoreGraphics
import Foundation

/// Geometry of the vehicle badge: a capsule (a circle when `width == height`) with a heading arrow outside it.
enum BadgeGeometry {
    /// Offset from the capsule centre to its outline along `bearing` (degrees clockwise from north),
    /// plus the unit direction vector of that bearing (screen coordinates, y down).
    static func boundaryPoint(bearing: Double, width: CGFloat, height: CGFloat) -> (point: CGPoint, direction: CGPoint) {
        let rad = bearing * .pi / 180
        let dx = CGFloat(sin(rad)), dy = CGFloat(-cos(rad))
        let r = height / 2
        let half = max(0, (width - height) / 2)  // half length of the straight part
        // Hit the straight top/bottom edges first.
        var t: CGFloat = .greatestFiniteMagnitude
        if abs(dy) > 0.000_001 { t = r / abs(dy) }
        if abs(dx) * t > half {
            // Otherwise it leaves through an end cap: circle of radius r centred at (±half, 0).
            let ex = dx >= 0 ? half : -half
            let b = dx * ex
            let disc = max(0, b * b - (ex * ex - r * r))
            t = b + disc.squareRoot()
        }
        return (CGPoint(x: dx * t, y: dy * t), CGPoint(x: dx, y: dy))
    }

    /// Distance from the capsule outline (centre-origin point) to the outline measure, for tests.
    static func capsuleDistance(_ p: CGPoint, width: CGFloat, height: CGFloat) -> CGFloat {
        let r = height / 2
        let half = max(0, (width - height) / 2)
        let cx = min(max(p.x, -half), half)
        return hypot(p.x - cx, p.y) - r
    }

    static let arrowLength: CGFloat = 12
    static let arrowBase: CGFloat = 12
    static let arrowOverlap: CGFloat = 2

    /// Triangle with its base `arrowOverlap` inside the outline and its apex `arrowLength - arrowOverlap` outside.
    static func arrowPoints(bearing: Double, width: CGFloat, height: CGFloat) -> [CGPoint] {
        let (p, d) = boundaryPoint(bearing: bearing, width: width, height: height)
        let base = CGPoint(x: p.x - d.x * arrowOverlap, y: p.y - d.y * arrowOverlap)
        let apex = CGPoint(x: base.x + d.x * arrowLength, y: base.y + d.y * arrowLength)
        let n = CGPoint(x: -d.y, y: d.x)
        let h = arrowBase / 2
        return [
            apex,
            CGPoint(x: base.x + n.x * h, y: base.y + n.y * h),
            CGPoint(x: base.x - n.x * h, y: base.y - n.y * h),
        ]
    }
}
