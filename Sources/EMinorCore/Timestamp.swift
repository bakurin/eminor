import Foundation

/// Frontmatter timestamps: lenient RFC 3339 on read, `yyyy-MM-ddTHH:mm:ssZ` in UTC on write.
public enum Timestamp {
    /// Reads a date with an optional time, as accepted for frontmatter.
    ///
    /// The date and time are separated by `T`, `t` or a space; the time has minutes, optional seconds and optional
    /// fractional seconds; the offset is `Z`, `z`, `±HH:MM` or absent. Values without an offset, and dates without a
    /// time, are UTC. Returns `nil` for anything else, including out-of-range fields.
    static func parse(_ text: some StringProtocol) -> Date? {
        var scanner = ByteScanner(Array(text.utf8))
        guard let year = scanner.number(digits: 4), scanner.consume("-"),
            let month = scanner.number(digits: 2), scanner.consume("-"),
            let day = scanner.number(digits: 2),
            (1...12).contains(month), (1...daysInMonth(month, year: year)).contains(day)
        else {
            return nil
        }
        let midnight = daysSinceEpoch(year: year, month: month, day: day) * secondsPerDay
        if scanner.isAtEnd {
            return Date(timeIntervalSince1970: TimeInterval(midnight))
        }

        guard scanner.consume("T") || scanner.consume("t") || scanner.consume(" "),
            let hour = scanner.number(digits: 2), scanner.consume(":"),
            let minute = scanner.number(digits: 2),
            hour <= 23, minute <= 59
        else {
            return nil
        }
        var second = 0
        var fraction = 0.0
        if scanner.consume(":") {
            guard let value = scanner.number(digits: 2), value <= 59 else {
                return nil
            }
            second = value
            if scanner.consume(".") {
                guard let value = scanner.fraction() else {
                    return nil
                }
                fraction = value
            }
        }

        var offset = 0
        if scanner.consume("Z") || scanner.consume("z") {
            offset = 0
        } else if let sign = scanner.sign() {
            guard let offsetHour = scanner.number(digits: 2), scanner.consume(":"),
                let offsetMinute = scanner.number(digits: 2),
                offsetHour <= 23, offsetMinute <= 59
            else {
                return nil
            }
            offset = sign * (offsetHour * 3600 + offsetMinute * 60)
        }
        guard scanner.isAtEnd else {
            return nil
        }
        let seconds = midnight + hour * 3600 + minute * 60 + second - offset
        return Date(timeIntervalSince1970: TimeInterval(seconds) + fraction)
    }

    /// Writes `date` in UTC as `yyyy-MM-ddTHH:mm:ssZ`, the form frontmatter dates are written in.
    ///
    /// Fractional seconds are dropped, rounding towards the past, and dates outside the years 0000 to 9999 are
    /// clamped to that range, so the result always reads back as a frontmatter date.
    public static func format(_ date: Date) -> String {
        let seconds = Int(truncated(date).timeIntervalSince1970)
        var days = seconds / secondsPerDay
        if seconds % secondsPerDay < 0 {
            days -= 1
        }
        let secondOfDay = seconds - days * secondsPerDay
        let (year, month, day) = civilDate(daysSinceEpoch: days)
        let calendarDay = [padded(year, 4), padded(month, 2), padded(day, 2)].joined(separator: "-")
        let clock = [padded(secondOfDay / 3600, 2), padded(secondOfDay / 60 % 60, 2), padded(secondOfDay % 60, 2)]
            .joined(separator: ":")
        return "\(calendarDay)T\(clock)Z"
    }

    /// `date` without its fractional seconds, rounded towards the past, and limited to the years 0000 to 9999 that
    /// `parse` reads, so whatever `format` writes reads back as the same date.
    static func truncated(_ date: Date) -> Date {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        guard !seconds.isNaN else {
            return Date(timeIntervalSince1970: earliestSecond)
        }
        return Date(timeIntervalSince1970: min(max(seconds, earliestSecond), latestSecond))
    }

    private static let secondsPerDay = 86_400
    private static let earliestSecond = TimeInterval(daysSinceEpoch(year: 0, month: 1, day: 1) * secondsPerDay)
    private static let latestSecond = TimeInterval(
        daysSinceEpoch(year: 9999, month: 12, day: 31) * secondsPerDay + secondsPerDay - 1
    )

    private static func daysInMonth(_ month: Int, year: Int) -> Int {
        switch month {
        case 2:
            isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11:
            30
        default:
            31
        }
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
    }

    // RFC 3339 dates are proleptic Gregorian, while Calendar's Gregorian switches to Julian dates before 1582 and
    // returns optional results; 400-year eras keep the arithmetic exact for every year
    private static func daysSinceEpoch(year: Int, month: Int, day: Int) -> Int {
        let shiftedYear = month <= 2 ? year - 1 : year
        let era = (shiftedYear >= 0 ? shiftedYear : shiftedYear - 399) / 400
        let yearOfEra = shiftedYear - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func civilDate(daysSinceEpoch days: Int) -> (year: Int, month: Int, day: Int) {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }

    /// `value` in decimal with leading zeros up to `width` digits.
    static func padded(_ value: Int, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}

private struct ByteScanner {
    private let bytes: [UInt8]
    private var index = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var isAtEnd: Bool {
        index == bytes.count
    }

    mutating func consume(_ character: Unicode.Scalar) -> Bool {
        guard index < bytes.count, bytes[index] == UInt8(ascii: character) else {
            return false
        }
        index += 1
        return true
    }

    mutating func sign() -> Int? {
        if consume("+") {
            return 1
        }
        if consume("-") {
            return -1
        }
        return nil
    }

    mutating func number(digits count: Int) -> Int? {
        guard index + count <= bytes.count else {
            return nil
        }
        var value = 0
        for byte in bytes[index..<index + count] {
            guard let digit = Self.digit(byte) else {
                return nil
            }
            value = value * 10 + digit
        }
        index += count
        return value
    }

    /// One or more digits read as the fractional part of a second.
    mutating func fraction() -> Double? {
        let start = index
        while index < bytes.count, Self.digit(bytes[index]) != nil {
            index += 1
        }
        guard index > start else {
            return nil
        }
        return Double("0." + String(decoding: bytes[start..<index], as: UTF8.self))
    }

    private static func digit(_ byte: UInt8) -> Int? {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) ? Int(byte - UInt8(ascii: "0")) : nil
    }
}
