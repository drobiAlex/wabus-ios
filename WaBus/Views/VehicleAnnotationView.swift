import SwiftUI

/// Compact map badge: the line number inside a capsule, with a separate arrowhead just outside the capsule
/// outline pointing along the vehicle's bearing (no arrow when the bearing is unknown).
/// Drawn in one `Canvas` (white outline, then fill) so many markers stay cheap.
struct VehicleAnnotationView: View {
    let vehicle: Vehicle
    var heading: Double?
    var isSelected: Bool = false

    private static let badgeHeight: CGFloat = 26
    private static let margin: CGFloat = 8
    private static let reach = BadgeGeometry.arrowLength - BadgeGeometry.arrowOverlap

    /// One digit is a circle; each further digit widens the capsule.
    private var badgeWidth: CGFloat {
        let digits = max(1, vehicle.line.count)
        return Self.badgeHeight + CGFloat(digits - 1) * 9
    }

    var body: some View {
        let outline: CGFloat = isSelected ? 3.5 : 2
        let width = badgeWidth
        let fill = vehicle.type.color
        let bearing = heading
        ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let capsule = Path(
                    roundedRect: CGRect(x: c.x - width / 2, y: c.y - Self.badgeHeight / 2, width: width, height: Self.badgeHeight),
                    cornerRadius: Self.badgeHeight / 2, style: .continuous
                )
                var arrow = Path()
                if let bearing {
                    let pts = BadgeGeometry.arrowPoints(bearing: bearing, width: width, height: Self.badgeHeight)
                        .map { CGPoint(x: c.x + $0.x, y: c.y + $0.y) }
                    arrow.move(to: pts[0]); arrow.addLine(to: pts[1]); arrow.addLine(to: pts[2]); arrow.closeSubpath()
                }
                // White outline around badge and arrow, then the fill (the arrow's tip is rounded by the stroke join).
                ctx.stroke(capsule, with: .color(.white), style: StrokeStyle(lineWidth: outline * 2, lineJoin: .round))
                ctx.stroke(arrow, with: .color(.white), style: StrokeStyle(lineWidth: outline * 2 + 3, lineJoin: .round))
                ctx.fill(capsule, with: .color(fill))
                ctx.fill(arrow, with: .color(fill))
                ctx.stroke(arrow, with: .color(fill), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }
            Text(vehicle.line)
                .font(.system(size: vehicle.line.count > 3 ? 11 : 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: width - 4)
        }
        .frame(
            width: width + 2 * (Self.margin + Self.reach),
            height: Self.badgeHeight + 2 * (Self.margin + Self.reach)
        )
        .scaleEffect(isSelected ? 1.18 : 1.0)
        .animation(DS.spring, value: isSelected)
        .frame(minWidth: DS.Size.minTapTarget, minHeight: DS.Size.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityHint(isSelected ? "Selected. Double tap for details." : "Double tap to select.")
    }

    private var accessibilityDescription: String {
        var text = "\(vehicle.type.label) \(vehicle.line)"
        if let headsign = vehicle.headsign, !headsign.isEmpty { text += " towards \(headsign)" }
        if let heading { text += ", heading \(VehicleHeading.compassName(heading))" }
        return text
    }
}

#Preview("Bearings x digits") {
    let bearings: [Double] = [0, 45, 90, 135, 180, 225, 270, 315]
    let lines = ["8", "28", "162"]
    ScrollView {
        VStack(spacing: 0) {
            ForEach(lines, id: \.self) { line in
                HStack(spacing: 0) {
                    ForEach(bearings, id: \.self) { b in
                        VehicleAnnotationView(vehicle: .preview(line: line, type: line == "28" ? .tram : .bus), heading: b)
                    }
                }
            }
            VehicleAnnotationView(vehicle: .preview(line: "162", type: .bus), heading: nil)
        }
    }
    .background(Color(white: 0.9))
}

private extension Vehicle {
    static func preview(line: String, type: VehicleType) -> Vehicle {
        Vehicle(key: line, vehicleNumber: "1", type: type, line: line, brigade: "1", lat: 52.23, lon: 21.01,
                timestamp: .now, tileId: "t", updatedAt: .now, bearing: nil, headsign: nil)
    }
}

/// Compact line badge (capsule, mode colour, white number) shared by the map marker style and the bottom card.
struct LineBadge: View {
    let line: String
    let type: VehicleType

    var body: some View {
        Text(line)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(minWidth: 40, minHeight: 32)
            .background(Capsule().fill(type.color))
            .accessibilityHidden(true)
    }
}
