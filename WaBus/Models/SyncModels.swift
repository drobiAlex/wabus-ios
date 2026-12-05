import Foundation
import os

private let syncModelsLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WaBus", category: "SyncModels")

// MARK: - Tolerant ISO 8601 date strategy

extension JSONDecoder.DateDecodingStrategy {
    /// Accepts ISO 8601 timestamps with or without fractional seconds.
    /// The backend (Go, RFC3339Nano) emits up to 9 fractional digits, e.g.
    /// `2026-12-05T17:33:12.587118415+01:00`, which `.iso8601` rejects.
    /// Fractional digits are normalised to exactly 3 (truncated or zero-padded)
    /// before parsing, so millisecond precision is kept and the rest is dropped.
    /// Formatters are created per call, so nothing non-Sendable is shared.
    static var tolerantISO8601: JSONDecoder.DateDecodingStrategy {
        .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = TolerantISO8601.parse(string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO 8601 date: \(string)"
            )
        }
    }
}

enum TolerantISO8601 {
    static func parse(_ string: String) -> Date? {
        var normalized = string
        var hasFraction = false

        if let tIndex = string.firstIndex(of: "T"),
           let dot = string[tIndex...].firstIndex(of: ".") {
            var end = string.index(after: dot)
            while end < string.endIndex, string[end].isASCII, string[end].isNumber {
                end = string.index(after: end)
            }
            var fraction = String(string[string.index(after: dot)..<end].prefix(3))
            if fraction.isEmpty { return nil }
            while fraction.count < 3 { fraction += "0" }
            normalized = String(string[..<dot]) + "." + fraction + String(string[end...])
            hasFraction = true
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = hasFraction
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter.date(from: normalized)
    }
}

// MARK: - Lossy array decoding

/// Wraps an element so that one bad element does not fail the whole array.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    /// Decodes an array element by element, dropping elements that fail. Throws only if the key is missing/not an array.
    func decodeLossyArray<T: Decodable>(_ type: T.Type, forKey key: Key, name: String) throws -> [T] {
        let wrapped = try decode([Lossy<T>].self, forKey: key)
        let values = wrapped.compactMap(\.value)
        if values.count != wrapped.count {
            syncModelsLogger.warning("Dropped \(wrapped.count - values.count) undecodable \(name, privacy: .public) element(s) of \(wrapped.count)")
        }
        return values
    }

    /// Like `decodeLossyArray`, but a missing/invalid array becomes `[]` (with a warning).
    func decodeOptionalLossyArray<T: Decodable>(_ type: T.Type, forKey key: Key, name: String) -> [T] {
        do {
            return try decodeLossyArray(type, forKey: key, name: name)
        } catch {
            syncModelsLogger.warning("Could not decode \(name, privacy: .public), using empty array: \(String(describing: error), privacy: .public)")
            return []
        }
    }
}

// MARK: - Calendar Models
//
// The backend's Calendar / CalendarDate Go structs have no json tags, so /v1/sync
// currently emits PascalCase keys (ServiceID, Date, ExceptionType, ...). Decoding
// accepts both these and the intended snake_case keys; encoding (disk cache) uses snake_case.

struct GTFSCalendar: Codable, Identifiable, Sendable {
    let serviceId: String
    let monday: Bool
    let tuesday: Bool
    let wednesday: Bool
    let thursday: Bool
    let friday: Bool
    let saturday: Bool
    let sunday: Bool
    let startDate: String
    let endDate: String

    var id: String { serviceId }

    enum CodingKeys: String, CodingKey {
        case serviceId = "service_id"
        case monday, tuesday, wednesday, thursday, friday, saturday, sunday
        case startDate = "start_date"
        case endDate = "end_date"
    }

    private enum PascalKeys: String, CodingKey {
        case serviceId = "ServiceID"
        case monday = "Monday"
        case tuesday = "Tuesday"
        case wednesday = "Wednesday"
        case thursday = "Thursday"
        case friday = "Friday"
        case saturday = "Saturday"
        case sunday = "Sunday"
        case startDate = "StartDate"
        case endDate = "EndDate"
    }

    init(from decoder: Decoder) throws {
        let snake = try decoder.container(keyedBy: CodingKeys.self)
        if snake.contains(.serviceId) {
            serviceId = try snake.decode(String.self, forKey: .serviceId)
            monday = try snake.decode(Bool.self, forKey: .monday)
            tuesday = try snake.decode(Bool.self, forKey: .tuesday)
            wednesday = try snake.decode(Bool.self, forKey: .wednesday)
            thursday = try snake.decode(Bool.self, forKey: .thursday)
            friday = try snake.decode(Bool.self, forKey: .friday)
            saturday = try snake.decode(Bool.self, forKey: .saturday)
            sunday = try snake.decode(Bool.self, forKey: .sunday)
            startDate = try snake.decode(String.self, forKey: .startDate)
            endDate = try snake.decode(String.self, forKey: .endDate)
        } else {
            let pascal = try decoder.container(keyedBy: PascalKeys.self)
            serviceId = try pascal.decode(String.self, forKey: .serviceId)
            monday = try pascal.decode(Bool.self, forKey: .monday)
            tuesday = try pascal.decode(Bool.self, forKey: .tuesday)
            wednesday = try pascal.decode(Bool.self, forKey: .wednesday)
            thursday = try pascal.decode(Bool.self, forKey: .thursday)
            friday = try pascal.decode(Bool.self, forKey: .friday)
            saturday = try pascal.decode(Bool.self, forKey: .saturday)
            sunday = try pascal.decode(Bool.self, forKey: .sunday)
            startDate = try pascal.decode(String.self, forKey: .startDate)
            endDate = try pascal.decode(String.self, forKey: .endDate)
        }
    }
}

struct CalendarDate: Codable, Sendable {
    let serviceId: String
    let date: String  // YYYYMMDD
    let exceptionType: Int  // 1 = service added, 2 = service removed

    enum CodingKeys: String, CodingKey {
        case serviceId = "service_id"
        case date
        case exceptionType = "exception_type"
    }

    private enum PascalKeys: String, CodingKey {
        case serviceId = "ServiceID"
        case date = "Date"
        case exceptionType = "ExceptionType"
    }

    init(from decoder: Decoder) throws {
        let snake = try decoder.container(keyedBy: CodingKeys.self)
        if snake.contains(.serviceId) {
            serviceId = try snake.decode(String.self, forKey: .serviceId)
            date = try snake.decode(String.self, forKey: .date)
            exceptionType = try snake.decode(Int.self, forKey: .exceptionType)
        } else {
            let pascal = try decoder.container(keyedBy: PascalKeys.self)
            serviceId = try pascal.decode(String.self, forKey: .serviceId)
            date = try pascal.decode(String.self, forKey: .date)
            exceptionType = try pascal.decode(Int.self, forKey: .exceptionType)
        }
    }
}

// MARK: - Sync Response

struct SyncResponse: Codable, Sendable {
    let routes: [Route]
    let stops: [Stop]
    let calendars: [GTFSCalendar]
    let calendarDates: [CalendarDate]
    let version: String
    let generatedAt: Date

    enum CodingKeys: String, CodingKey {
        case routes, stops, calendars, version
        case calendarDates = "calendar_dates"
        case generatedAt = "generated_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Essential data: bad elements are skipped, a missing array is an error.
        routes = try container.decodeLossyArray(Route.self, forKey: .routes, name: "routes")
        stops = try container.decodeLossyArray(Stop.self, forKey: .stops, name: "stops")
        // Calendars are optional: missing or broken data becomes [] and never fails the sync.
        calendars = container.decodeOptionalLossyArray(GTFSCalendar.self, forKey: .calendars, name: "calendars")
        calendarDates = container.decodeOptionalLossyArray(CalendarDate.self, forKey: .calendarDates, name: "calendar_dates")
        version = try container.decode(String.self, forKey: .version)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
    }
}

struct SyncCheckResponse: Codable, Sendable {
    let version: String
    let hasUpdates: Bool
    let lastUpdate: Date

    enum CodingKeys: String, CodingKey {
        case version
        case hasUpdates = "has_updates"
        case lastUpdate = "last_update"
    }
}
