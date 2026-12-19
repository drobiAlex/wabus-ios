import CoreGraphics
import Testing
@testable import WaBus

struct BadgeGeometryTests {
    @Test(arguments: [0.0, 45, 90, 135, 180, 225, 270, 315, 20, 70, 110])
    func boundaryPointLiesOnCapsuleOutline(bearing: Double) {
        for (w, h) in [(44.0, 26.0), (35.0, 26.0), (26.0, 26.0)] {
            let (p, d) = BadgeGeometry.boundaryPoint(bearing: bearing, width: w, height: h)
            #expect(abs(BadgeGeometry.capsuleDistance(p, width: w, height: h)) < 0.001)
            // The point lies on the ray from the centre along the bearing.
            #expect(abs(p.x * d.y - p.y * d.x) < 0.001)
        }
    }

    @Test func cardinalPoints() {
        let n = BadgeGeometry.boundaryPoint(bearing: 0, width: 44, height: 26).point
        #expect(abs(n.x) < 0.001 && abs(n.y + 13) < 0.001)
        let e = BadgeGeometry.boundaryPoint(bearing: 90, width: 44, height: 26).point
        #expect(abs(e.x - 22) < 0.001 && abs(e.y) < 0.001)
        let s = BadgeGeometry.boundaryPoint(bearing: 180, width: 44, height: 26).point
        #expect(abs(s.y - 13) < 0.001)
    }

    @Test func arrowBaseOverlapsOutlineApexOutside() {
        let pts = BadgeGeometry.arrowPoints(bearing: 135, width: 44, height: 26)
        #expect(BadgeGeometry.capsuleDistance(pts[0], width: 44, height: 26) > 8)
        #expect(BadgeGeometry.capsuleDistance(pts[1], width: 44, height: 26) < 1)
    }
}
