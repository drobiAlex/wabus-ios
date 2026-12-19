import CoreGraphics
import Testing
@testable import WaBus

struct BadgeGeometryTests {
    private let r: CGFloat = 17
    private var d: CGFloat { r * BadgeGeometry.tipFactor }

    @Test(arguments: [0.0, 45, 90, 135, 180, 225, 270, 315, 20, 200])
    func tangentPointsAreTangent(bearing: Double) {
        let (tip, t1, t2) = BadgeGeometry.tangentPoints(bearing: bearing, radius: r, tipDistance: d)
        for t in [t1, t2] {
            #expect(abs(hypot(t.x, t.y) - r) < 0.001)                       // on the circle
            #expect(abs((tip.x - t.x) * t.x + (tip.y - t.y) * t.y) < 0.001) // tip-tangent is perpendicular to the radius
        }
        #expect(abs(hypot(tip.x, tip.y) - d) < 0.001)
    }

    @Test func tipFollowsBearing() {
        let n = BadgeGeometry.tangentPoints(bearing: 0, radius: r, tipDistance: d).tip
        #expect(abs(n.x) < 0.001 && abs(n.y + d) < 0.001)
        let e = BadgeGeometry.tangentPoints(bearing: 90, radius: r, tipDistance: d).tip
        #expect(abs(e.x - d) < 0.001 && abs(e.y) < 0.001)
    }

    @Test func symmetricAboutAxis() {
        let (_, a, b) = BadgeGeometry.tangentPoints(bearing: 0, radius: r, tipDistance: d)
        #expect(abs(a.y - b.y) < 0.001 && abs(a.x + b.x) < 0.001)
        #expect(a.y < 0)  // both tangent points are on the tip side
    }

    @Test func pathStaysWithinTipDistance() {
        let box = BadgeGeometry.path(center: .zero, bearing: 45).boundingRect
        #expect(box.maxX <= d + 0.01 && box.minX >= -r - 0.01)
        let circle = BadgeGeometry.path(center: .zero, bearing: nil).boundingRect
        #expect(abs(circle.width - 2 * r) < 0.001)
    }
}
