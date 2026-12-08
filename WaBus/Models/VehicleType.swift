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
        case .bus: Color(red: 0.20, green: 0.48, blue: 1.0)
        case .tram: Color(red: 1.0, green: 0.27, blue: 0.35)
        }
    }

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
