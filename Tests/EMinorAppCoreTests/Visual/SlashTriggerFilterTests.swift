#if os(macOS)
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct SlashTriggerFilterTests {
        private struct FilterCase: Sendable {
            let text: String
            let slashAt: Int
            let expected: Bool
        }

        private static let cases: [FilterCase] = [
            FilterCase(text: "/", slashAt: 0, expected: true),
            FilterCase(text: "a\n/", slashAt: 2, expected: true),
            FilterCase(text: "a\r\n/", slashAt: 3, expected: true),
            FilterCase(text: "a /", slashAt: 2, expected: true),
            FilterCase(text: "a\t/", slashAt: 2, expected: true),
            FilterCase(text: "> /", slashAt: 2, expected: true),
            FilterCase(text: ">/", slashAt: 1, expected: true),
            FilterCase(text: "a/", slashAt: 1, expected: false),
            FilterCase(text: "1/", slashAt: 1, expected: false),
            FilterCase(text: "//", slashAt: 1, expected: false),
            FilterCase(text: "a./", slashAt: 2, expected: false),
            FilterCase(text: "(/", slashAt: 1, expected: false),
            FilterCase(text: "a", slashAt: 0, expected: false),
            FilterCase(text: "a /", slashAt: 5, expected: false),
            FilterCase(text: "a /", slashAt: -1, expected: false),
        ]

        @Test(arguments: cases)
        private func onlyALineStartSpaceTabOrQuoteMarkerPasses(_ testCase: FilterCase) {
            let result = SlashTriggerFilter.mayOpen(slashAt: testCase.slashAt, text: testCase.text as NSString)

            #expect(result == testCase.expected)
        }
    }
#endif
