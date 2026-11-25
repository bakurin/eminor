import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct TimestampTests {
    // 2024-01-01T00:00:00Z
    private static let newYear2024: TimeInterval = 1_704_067_200
    private static let time = 14.0 * 3600 + 3 * 60

    private static let combinations: [(text: String, seconds: TimeInterval)] = {
        let separators = ["T", "t", " "]
        let times: [(String, TimeInterval)] = [
            ("14:03", time),
            ("14:03:11", time + 11),
            ("14:03:11.5", time + 11.5),
            ("14:03:11.250", time + 11.25),
        ]
        let offsets: [(String, TimeInterval)] = [
            ("Z", 0),
            ("z", 0),
            ("+02:00", -7200),
            ("-05:30", 19_800),
            ("", 0),
        ]
        var result: [(String, TimeInterval)] = []
        for separator in separators {
            for (clock, clockSeconds) in times {
                for (offset, offsetSeconds) in offsets {
                    result.append(
                        ("2024-01-01\(separator)\(clock)\(offset)", newYear2024 + clockSeconds + offsetSeconds)
                    )
                }
            }
        }
        return result
    }()

    @Test(arguments: combinations)
    func parseAcceptsEveryLenientCombination(text: String, seconds: TimeInterval) {
        #expect(Timestamp.parse(text)?.timeIntervalSince1970 == seconds)
    }

    private static let utcCases: [(text: String, seconds: TimeInterval)] = [
        ("2024-01-01", newYear2024),
        ("2024-02-29", newYear2024 + 59 * 86_400),
        ("2000-02-29", 951_782_400),
        ("1970-01-01T00:00:00Z", 0),
        ("1969-12-31T23:59:59Z", -1),
        ("2026-11-22T14:03:11Z", 1_795_356_191),
        ("2024-12-31T23:59:59+23:59", 1_735_689_599 - 86_340),
    ]

    @Test(arguments: utcCases)
    func parseReadsDatesAsUTC(text: String, seconds: TimeInterval) {
        #expect(Timestamp.parse(text)?.timeIntervalSince1970 == seconds)
    }

    @Test(arguments: [
        "",
        "2024",
        "2024-1-01",
        "2024-01-1",
        "24-01-01",
        "2024/01/01",
        "2024-13-01",
        "2024-00-10",
        "2024-01-00",
        "2024-01-32",
        "2023-02-29",
        "2024-04-31",
        "2024-01-01T",
        "2024-01-01T14",
        "2024-01-01T14:3",
        "2024-01-01T1403",
        "2024-01-01T24:00",
        "2024-01-01T14:60",
        "2024-01-01T14:03:60",
        "2024-01-01T14:03.5",
        "2024-01-01T14:03:11.",
        "2024-01-01T14:03:11,5",
        "2024-01-01T14:03+0200",
        "2024-01-01T14:03+02",
        "2024-01-01T14:03+24:00",
        "2024-01-01T14:03 Z",
        "2024-01-01Z",
        "2024-01-01x",
        "2024-01-01_14:03",
        " 2024-01-01",
        "2024-01-01 ",
        "2024-01-01T14:03:11Z extra",
        "\u{FF12}\u{FF10}\u{FF12}\u{FF14}-01-01",
    ])
    func parseRejectsInvalidStrings(text: String) {
        #expect(Timestamp.parse(text) == nil)
    }

    private static let formatCases: [(seconds: TimeInterval, expected: String)] = [
        (newYear2024, "2024-01-01T00:00:00Z"),
        (newYear2024 + 0.999, "2024-01-01T00:00:00Z"),
        (1_795_356_191.75, "2026-11-22T14:03:11Z"),
        (951_782_400 + 86_399, "2000-02-29T23:59:59Z"),
        (-0.5, "1969-12-31T23:59:59Z"),
        (0, "1970-01-01T00:00:00Z"),
        (-62_167_219_200, "0000-01-01T00:00:00Z"),
        (-62_162_121_600, "0000-02-29T00:00:00Z"),
        (253_402_300_799.5, "9999-12-31T23:59:59Z"),
    ]

    @Test(arguments: formatCases)
    func formatTruncatesToSecondsInUTC(seconds: TimeInterval, expected: String) {
        expectSameBytes(Timestamp.format(Date(timeIntervalSince1970: seconds)), expected)
    }

    @Test(arguments: formatCases)
    func truncatedDropsFractionalSecondsTowardsThePast(seconds: TimeInterval, expected: String) {
        let truncated = Timestamp.truncated(Date(timeIntervalSince1970: seconds))
        #expect(truncated.timeIntervalSince1970 == seconds.rounded(.down))
        expectSameBytes(Timestamp.format(truncated), expected)
    }

    @Test(arguments: [
        (-62_167_219_200.5, "0000-01-01T00:00:00Z"),
        (-1e300, "0000-01-01T00:00:00Z"),
        (-.infinity, "0000-01-01T00:00:00Z"),
        (.nan, "0000-01-01T00:00:00Z"),
        (253_402_300_800, "9999-12-31T23:59:59Z"),
        (1e300, "9999-12-31T23:59:59Z"),
        (.infinity, "9999-12-31T23:59:59Z"),
    ])
    func datesOutsideTheReadableYearsAreClampedAndParseBack(seconds: TimeInterval, expected: String) throws {
        let date = Date(timeIntervalSince1970: seconds)
        expectSameBytes(Timestamp.format(date), expected)
        let parsed = try #require(Timestamp.parse(Timestamp.format(date)))
        #expect(parsed == Timestamp.truncated(date))
    }

    @Test func formatOutputParsesBack() throws {
        let date = Date(timeIntervalSince1970: 1_795_356_191)
        let parsed = try #require(Timestamp.parse(Timestamp.format(date)))
        #expect(parsed == date)
    }
}
