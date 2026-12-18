import SwiftUI

struct VehicleAnnotationView: View {
    let vehicle: Vehicle
    var heading: Double?
    var isSelected: Bool = false
    /// Line colour (same source as the route polyline and line badges) and the text colour that sits on it.
    var fillColor: Color? = nil
    var textColor: Color = .white

    private var fill: Color { fillColor ?? vehicle.type.color }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: vehicle.type.systemImage)
                .font(.system(size: 13, weight: .heavy, design: .rounded))

            Text(vehicle.line)
                .font(DS.bodyBold)
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(fill)
        .clipShape(Capsule())
        .overlay {
            // Direction pointer: a small arrow on the capsule edge, on the side the vehicle is heading.
            if let heading {
                GeometryReader { proxy in
                    let rx = proxy.size.width / 2
                    let ry = proxy.size.height / 2
                    let s = sin(heading * .pi / 180)
                    let c = -cos(heading * .pi / 180)
                    // Distance from centre to the capsule outline along the heading, plus a little.
                    let edge = 1 / sqrt((s / rx) * (s / rx) + (c / ry) * (c / ry)) + 3
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(textColor)
                        .shadow(color: fill, radius: 1.5)
                        .shadow(color: .black.opacity(0.4), radius: 1)
                        .rotationEffect(.degrees(heading))
                        .position(x: rx + s * edge, y: ry + c * edge)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .overlay {
            if isSelected {
                Capsule()
                    .strokeBorder(textColor, lineWidth: 2.5)
            }
        }
        .shadow(color: isSelected ? fill.opacity(0.6) : .black.opacity(0.15), radius: isSelected ? 8 : 2, y: isSelected ? 0 : 1)
        .scaleEffect(isSelected ? 1.15 : 1.0)
        .animation(DS.spring, value: isSelected)
        .frame(minWidth: DS.Size.minTapTarget, minHeight: DS.Size.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityLabel(accessibilityDescription)
        .accessibilityHint(isSelected ? "Selected. Double tap for details." : "Double tap to select.")
    }

    private var accessibilityDescription: String {
        var text = "\(vehicle.type.label) line \(vehicle.line)"
        if let headsign = vehicle.headsign, !headsign.isEmpty { text += " to \(headsign)" }
        if let heading { text += ", heading \(VehicleHeading.compassName(heading))" }
        return text
    }
}
