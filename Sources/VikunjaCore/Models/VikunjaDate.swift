import Foundation

/// Helpers for parsing and formatting Vikunja ISO8601 timestamps, treating Go zero dates as `nil`.
public enum VikunjaDateCoding {
    private static let gregorianCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// Parses an optional ISO8601 date string from Vikunja, converting Go zero dates (`0001-01-01...`) to `nil`.
    public static func decodeOptionalDate(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        guard let parsed = parseISO8601(string) else { return nil }
        let year = gregorianCalendar.component(.year, from: parsed)
        return year <= 1 ? nil : parsed
    }

    /// Parses an ISO8601 string with or without fractional seconds.
    public static func parseISO8601(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    /// Formats a `Date` as an ISO8601 UTC string expected by Vikunja REST endpoints.
    public static func formatISO8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return formatter.string(from: date)
    }
}

extension KeyedDecodingContainer {
    /// Decodes a Vikunja optional date string while mapping Go's `0001-01-01T00:00:00Z` zero value to `nil`.
    func decodeVikunjaDateIfPresent(forKey key: Key) throws -> Date? {
        guard let raw = try decodeIfPresent(String.self, forKey: key) else {
            return nil
        }
        return VikunjaDateCoding.decodeOptionalDate(from: raw)
    }
}
