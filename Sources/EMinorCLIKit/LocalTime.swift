import Foundation

// Times in text output; built from calendar components rather than a date formatter, which depends on locale
enum LocalTime {
    static func format(_ date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let year = padded(components.year ?? 0, width: 4)
        let month = padded(components.month ?? 0, width: 2)
        let day = padded(components.day ?? 0, width: 2)
        let hour = padded(components.hour ?? 0, width: 2)
        let minute = padded(components.minute ?? 0, width: 2)
        return "\(year)-\(month)-\(day) \(hour):\(minute)"
    }

    private static func padded(_ value: Int, width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
