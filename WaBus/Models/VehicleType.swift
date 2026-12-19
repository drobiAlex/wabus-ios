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
    /// Buses: WTP/ZTM Warszawa bus purple, #880077 (GTFS route_color of ordinary bus lines). White text contrast about 9.1:1.
    static let busTint = Color(red: 0x88 / 255.0, green: 0x00 / 255.0, blue: 0x77 / 255.0)
    /// Trams: WTP/ZTM Warszawa tram red, #B60000 (GTFS route_color of all tram lines). White text contrast about 7.0:1.
    static let tramTint = Color(red: 0xB6 / 255.0, green: 0x00 / 255.0, blue: 0x00 / 255.0)
    /// Mixed clusters (buses and trams together).
    static let mixedTint = Color(red: 0.25, green: 0.26, blue: 0.29)
}
