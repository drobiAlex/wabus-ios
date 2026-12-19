import SwiftUI

/// Compact map badge: the line number inside a rounded badge, with a small pointed tip on the outline that
/// rotates around the badge towards the vehicle's bearing (no tip when the bearing is unknown).
/// The whole badge is one `Shape` (fill + white outline), so many markers stay cheap to draw.
struct VehicleAnnotationView: View {
    let vehicle: Vehicle
    var heading: Double?
    var isSelected: Bool = false

    private static let badgeHeight: CGFloat = 26
    private static let tipLength: CGFloat = 7
    private static let margin: CGFloat = 10

    /// One digit is a circle; each further digit widens the capsule.
    private var badgeWidth: CGFloat {
        let digits = max(1, vehicle.line.count)
        return Self.badgeHeight + CGFloat(digits - 1) * 9
    }

    var body: some View {
        let outline: CGFloat = isSelected ? 3.5 : 2
        ZStack {
            BadgeShape(width: badgeWidth, height: Self.badgeHeight, tipLength: Self.tipLength, bearing: heading)
                .stroke(.white, style: StrokeStyle(lineWidth: outline * 2, lineJoin: .round))
            BadgeShape(width: badgeWidth, height: Self.badgeHeight, tipLength: Self.tipLength, bearing: heading)
                .fill(vehicle.type.color)
            Text(vehicle.line)
                .font(.system(size: vehicle.line.count > 3 ? 11 : 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: badgeWidth - 4)
        }
        .frame(
            width: badgeWidth + 2 * (Self.margin + Self.tipLength),
            height: Self.badgeHeight + 2 * (Self.margin + Self.tipLength)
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

/// Capsule (a circle for narrow widths) plus a triangular tip merged into its outline at `bearing`
/// (degrees clockwise from north). Centred in the rect it is drawn in.
private struct BadgeShape: Shape {
    let width: CGFloat
    let height: CGFloat
    let tipLength: CGFloat
    let bearing: Double?

    func path(in rect: CGRect) -> Path {
        let cx = rect.midX, cy = rect.midY
        var path = Path()
        path.addRoundedRect(
            in: CGRect(x: cx - width / 2, y: cy - height / 2, width: width, height: height),
            cornerSize: CGSize(width: height / 2, height: height / 2),
            style: .continuous
        )
        guard let bearing else { return path }

        let rad = bearing * .pi / 180
        let dx = CGFloat(sin(rad)), dy = CGFloat(-cos(rad))
        let r = height / 2
        let half = (width - height) / 2  // half length of the straight part
        // Distance from the centre to the capsule outline along (dx, dy).
        var t: CGFloat = .greatestFiniteMagnitude
        if abs(dy) > 0.0001 { t = r / abs(dy) }
        if abs(dx) * t > half {
            let ex = dx >= 0 ? half : -half
            let b = dx * ex
            let disc = max(0, b * b - (half * half - r * r))
            t = b + disc.squareRoot()
        }
        let base = t - 3  // start inside the badge so the join is seamless
        let apex = t + tipLength
        let halfBase: CGFloat = 6.5
        let px = -dy, py = dx
        path.move(to: CGPoint(x: cx + dx * apex, y: cy + dy * apex))
        path.addLine(to: CGPoint(x: cx + dx * base + px * halfBase, y: cy + dy * base + py * halfBase))
        path.addLine(to: CGPoint(x: cx + dx * base - px * halfBase, y: cy + dy * base - py * halfBase))
        path.closeSubpath()
        return path
    }
}
