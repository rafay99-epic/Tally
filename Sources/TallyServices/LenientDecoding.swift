import Foundation

/// A number the API may send as a JSON number or a numeric string.
struct LenientNumber: Decodable {
    let value: Double

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let number = try? c.decode(Double.self), number.isFinite {
            value = number
        } else if let text = try? c.decode(String.self),
                  let number = Double(text.trimmingCharacters(in: .whitespaces)), number.isFinite {
            value = number
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a number")
        }
    }

    /// The value as a non-negative count. `Int(Double)` traps outside Int's range, and a drifted
    /// response must never crash the app, so out-of-range values clamp.
    var count: Int {
        value >= 9.0e18 ? Int.max : value <= 0 ? 0 : Int(value)
    }
}

/// A timestamp the API may send as Unix seconds, Unix milliseconds, or ISO 8601 with or without
/// fractional seconds.
struct LenientDate: Decodable {
    let date: Date

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let number = try? c.decode(LenientNumber.self), number.value > 0 {
            // Anything past 10^10 seconds (year 2286) must be milliseconds.
            date = Date(timeIntervalSince1970: number.value > 10_000_000_000 ? number.value / 1000 : number.value)
        } else if let text = try? c.decode(String.self),
                  let parsed = (try? Date(text, strategy: .iso8601.time(includingFractionalSeconds: true)))
                      ?? (try? Date(text, strategy: .iso8601)) {
            date = parsed
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a date")
        }
    }
}
