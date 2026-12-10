import Foundation

/// JSON encoder/decoder configured for Baby Buddy's Django REST Framework output.
///
/// DRF renders datetimes as ISO-8601 with a timezone offset and *optional* fractional
/// seconds (e.g. `2024-01-15T10:30:00.123456-05:00` or `2024-01-15T10:30:00-05:00`),
/// and plain dates as `YYYY-MM-DD`. We register tolerant strategies that round-trip both.
///
/// Note: Baby Buddy's `tags` field is a plain `[String]` on both read and write
/// (DRF `TagListSerializerField`), and `child` foreign keys are integer PKs — so no
/// custom container types are needed beyond date handling.
enum APICoders {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = APIDate.parse(raw) { return date }
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Unrecognized date format: \(raw)")
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(APIDate.isoDateTime.string(from: date))
        }
        return e
    }()
}

/// Date parsing/formatting helpers shared across DTOs.
enum APIDate {
    /// Full datetime with timezone, no fractional seconds (used for encoding writes).
    static let isoDateTime: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(_ raw: String) -> Date? {
        if let d = isoFractional.date(from: raw) { return d }
        if let d = isoDateTime.date(from: raw) { return d }
        if let d = parseDay(raw) { return d }
        return nil
    }

    // MARK: Calendar days

    // Baby Buddy's `DateField`s (`birth_date`, and `date` on weight, height, head circumference
    // and BMI) hold a calendar day with no time and no zone. Upstream checks one against
    // `timezone.localdate()` and refuses a day after today. These were read and written in UTC,
    // so in UTC−3 a measurement showed at 21:00 the day before, and one saved from 21:00 on
    // went up as tomorrow's date. A day is now read and written in the device's time zone.

    /// The `YYYY-MM-DD` day `date` falls on in `timeZone`.
    static func dayString(from date: Date, in timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let c = gregorian(in: timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The start, in `timeZone`, of the day a `YYYY-MM-DD` string names; nil for anything else.
    static func parseDay(_ raw: String, in timeZone: TimeZone = .autoupdatingCurrent) -> Date? {
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              raw.allSatisfy({ $0 == "-" || ("0"..."9").contains($0) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        let calendar = gregorian(in: timeZone)
        // From noon back to the start of the day: where daylight saving time begins at midnight
        // (as Brazil's did), that day has no 00:00 and starts at 01:00.
        guard let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: noon)
        guard check.year == year, check.month == month, check.day == day else { return nil } // 2024-02-30
        return calendar.startOfDay(for: noon)
    }

    private static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// Django `DurationField` strings, as Django REST Framework writes them: `HH:MM:SS[.ffffff]` with a
/// `"D "` day prefix past 24 hours (`"04:00:00"`, `"1 00:00:00"`). Used for `next_dose_interval`.
enum APIDuration {
    static func parse(_ raw: String) -> TimeInterval? {
        let dayParts = raw.split(separator: " ")
        guard dayParts.count <= 2 else { return nil }
        let days = dayParts.count == 2 ? Double(dayParts[0]) : 0
        let clock = dayParts.last?.split(separator: ":").map { Double($0) } ?? []
        guard let days, clock.count == 3, let h = clock[0], let m = clock[1], let s = clock[2] else { return nil }
        return days * 86_400 + h * 3600 + m * 60 + s
    }

    static func string(from seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let clock = String(format: "%02d:%02d:%02d", total % 86_400 / 3600, total % 3600 / 60, total % 60)
        return total >= 86_400 ? "\(total / 86_400) \(clock)" : clock
    }
}
