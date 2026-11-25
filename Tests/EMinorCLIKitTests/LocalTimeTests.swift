import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct LocalTimeTests {
    // 2026-11-22T14:03:11Z
    private static let afternoon = Date(timeIntervalSince1970: 1_795_356_191)
    // 2026-11-22T00:00:00Z
    private static let midnight = Date(timeIntervalSince1970: 1_795_305_600)
    // 2026-11-22T23:30:00Z
    private static let lateEvening = Date(timeIntervalSince1970: 1_795_390_200)
    // 2026-12-31T23:30:00Z
    private static let newYearsEve = Date(timeIntervalSince1970: 1_798_759_800)
    // 2027-01-01T00:30:00Z
    private static let newYearsDay = Date(timeIntervalSince1970: 1_798_763_400)

    @Test(arguments: [
        (afternoon, 0, "2026-11-22 14:03"),
        (afternoon, 3600, "2026-11-22 15:03"),
        (afternoon, -5 * 3600, "2026-11-22 09:03"),
        (midnight, 0, "2026-11-22 00:00"),
        (lateEvening, 1800, "2026-11-23 00:00"),
        (newYearsEve, 3600, "2027-01-01 00:30"),
        (newYearsDay, -3600, "2026-12-31 23:30"),
    ])
    func formatsInTheTimeZone(date: Date, secondsFromGMT: Int, expected: String) throws {
        let timeZone = try #require(TimeZone(secondsFromGMT: secondsFromGMT))

        expectSameBytes(LocalTime.format(date, in: timeZone), expected)
    }

    @Test func padsEarlyYears() throws {
        let timeZone = try #require(TimeZone(secondsFromGMT: 0))
        // 0099-03-04T05:06:00Z in the proleptic Gregorian calendar
        let date = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: timeZone, year: 99, month: 3, day: 4, hour: 5, minute: 6)
            )
        )

        expectSameBytes(LocalTime.format(date, in: timeZone), "0099-03-04 05:06")
    }
}
