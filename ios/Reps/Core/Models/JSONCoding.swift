import Foundation

/// JSON coders matching the web app's storage: dates are ISO-8601 strings with milliseconds
/// (`Date.toISOString()`), and decoding also accepts epoch milliseconds.
enum RepsJSON {
    static func encoder(pretty: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoString(date))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let millis = try? container.decode(Double.self), millis.isFinite {
                return Date(timeIntervalSince1970: millis / 1000)
            }
            let text = try container.decode(String.self)
            guard let date = parseDate(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date \(text)")
            }
            return date
        }
        return decoder
    }

    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let whole = ISO8601DateFormatter()

    static func isoString(_ date: Date) -> String { fractional.string(from: date) }

    /// The earliest timestamp that still sorts after `date` once both are stored (dates keep milliseconds).
    static func nextStamp(after date: Date) -> Date {
        Date(timeIntervalSince1970: ((date.timeIntervalSince1970 * 1000).rounded(.up) + 1) / 1000)
    }

    static func parseDate(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let date = fractional.date(from: trimmed) ?? whole.date(from: trimmed) { return date }
        if let millis = Double(trimmed) { return Date(timeIntervalSince1970: millis / 1000) }
        return nil
    }
}

extension KeyedDecodingContainer {
    /// Reads a number the web may have stored as an integer, a float or a numeric string.
    func decodeLenientInt(forKey key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(Double.self, forKey: key), value.isFinite { return Int(value.rounded()) }
        if let value = try? decode(String.self, forKey: key), let number = Double(value), number.isFinite { return Int(number.rounded()) }
        return nil
    }

    func decodeLenientDouble(forKey key: Key) -> Double? {
        if let value = try? decode(Double.self, forKey: key), value.isFinite { return value }
        if let value = try? decode(String.self, forKey: key), let number = Double(value), number.isFinite { return number }
        return nil
    }
}
