import SwiftUI

/// Map marker: a circle with the line number and, when the bearing is known, a pointer formed by the tangents to a
/// tip in the heading direction (one closed drop-shaped path, one white outline). Anchored at the circle centre.
struct VehicleAnnotationView: View {
    let vehicle: Vehicle
    var heading: Double?
    var isSelected: Bool = false

    private static let side: CGFloat = 80

    private var fontSize: CGFloat {
        switch vehicle.line.count {
        case ...2: 15
        case 3: 13
        default: 11
        }
    }

    var body: some View {
        let outline: CGFloat = isSelected ? 3 : 2
        let fill = vehicle.type.color
        let bearing = heading
        ZStack {
            Canvas { ctx, size in
                let shape = BadgeGeometry.path(center: CGPoint(x: size.width / 2, y: size.height / 2), bearing: bearing)
                ctx.fill(shape, with: .color(fill))
                ctx.stroke(shape, with: .color(.white), style: StrokeStyle(lineWidth: outline, lineJoin: .round))
            }
            Text(vehicle.line)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 2 * BadgeGeometry.radius - 6)
        }
        .frame(width: Self.side, height: Self.side)
        .scaleEffect(isSelected ? 1.2 : 1.0)
        .animation(DS.spring, value: isSelected)
        .contentShape(Circle().inset(by: (Self.side - DS.Size.minTapTarget) / 2))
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

#Preview("Bearings x labels") {
    let bearings: [Double] = [0, 45, 90, 135, 180, 225, 270, 315]
    let lines = ["8", "28", "162", "N14"]
    ScrollView {
        VStack(spacing: 0) {
            ForEach(lines, id: \.self) { line in
                HStack(spacing: 0) {
                    ForEach(bearings, id: \.self) { b in
                        VehicleAnnotationView(vehicle: .preview(line: line, type: line == "28" ? .tram : .bus), heading: b)
                            .scaleEffect(0.5)
                            .frame(width: 40, height: 40)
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
