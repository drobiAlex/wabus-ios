import SwiftUI

enum VehicleType: Int, Codable, Sendable {
    case bus = 1
    case tram = 2

    var label: String {
        switch self {
        case .bus: "Bus"
        case .tram: "Tram"
        }
    }

    var color: Color {
        switch self {
        case .bus: VehicleType.busColor
        case .tram: VehicleType.tramColor
        }
    }

    /// The single source of truth for colours: the vehicle type decides (see `Color.busTint` / `Color.tramTint`).
    static let busColor = Color.busTint
    static let tramColor = Color.tramTint

    var systemImage: String {
        switch self {
        case .bus: "bus.fill"
        case .tram: "tram.fill"
        }
    }
}

extension RouteType {
    /// The live-vehicle type matching this GTFS route type (`nil` for `.other`).
    var vehicleType: VehicleType? {
        switch self {
        case .bus: return .bus
        case .tram: return .tram
        case .other: return nil
        }
    }
}

extension Color {
    /// Buses: deep indigo, #3340A6. White text contrast about 9:1.
    static let busTint = Color(red: 0x33 / 255.0, green: 0x40 / 255.0, blue: 0xA6 / 255.0)
    /// Trams: warm red, #C8372D. White text contrast about 5.3:1.
    static let tramTint = Color(red: 0xC8 / 255.0, green: 0x37 / 255.0, blue: 0x2D / 255.0)
    /// Mixed clusters (buses and trams together).
    static let mixedTint = Color(red: 0.25, green: 0.26, blue: 0.29)
}
