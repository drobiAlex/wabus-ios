import SwiftUI

enum RouteType: Int, Codable, Sendable {
    case tram = 0
    case bus = 3
    /// Any other GTFS route_type (1 metro, 2 rail, 4-7 ferry/cable/gondola/funicular, ...).
    case other = -1

    /// Unknown raw values map to `.other` instead of throwing.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(Int.self)
        self = RouteType(rawValue: raw) ?? .other
    }

    var displayName: String {
        switch self {
        case .tram: "Tram"
        case .bus: "Bus"
        case .other: "Other"
        }
    }

    var icon: String {
        switch self {
        case .tram: "tram.fill"
        case .bus: "bus.fill"
        case .other: "train.side.front.car"
        }
    }

    var color: Color {
        switch self {
        case .bus: VehicleType.bus.color
        case .tram: VehicleType.tram.color
        case .other: Color(red: 0.55, green: 0.55, blue: 0.60)
        }
    }
}

struct Route: Codable, Identifiable, Sendable {
    let id: String
    let shortName: String
    let longName: String
    let type: RouteType
    let color: String
    let textColor: String

    enum CodingKeys: String, CodingKey {
        case id
        case shortName = "short_name"
        case longName = "long_name"
        case type, color
        case textColor = "text_color"
    }

    /// The vehicle type decides the colour; GTFS `route_color` is not used.
    var displayColor: Color { type.color }

    var displayTextColor: Color { .white }
}

struct RoutesResponse: Codable {
    let routes: [Route]
    let count: Int
    let serverTime: Date

    enum CodingKeys: String, CodingKey {
        case routes, count
        case serverTime = "server_time"
    }
}
