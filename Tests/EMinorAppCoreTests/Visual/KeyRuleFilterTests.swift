#if os(macOS)
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct KeyRuleFilterTests {
        private struct RuleCase: Sendable {
            let text: String
            let selection: NSRange
            let expected: Bool
        }

        private static let ruleCases: [RuleCase] = [
            RuleCase(text: "plain\ntext", selection: NSRange(location: 2, length: 0), expected: false),
            RuleCase(text: "- item", selection: NSRange(location: 3, length: 0), expected: true),
            RuleCase(text: "* item", selection: NSRange(location: 0, length: 0), expected: true),
            RuleCase(text: "+ item", selection: NSRange(location: 0, length: 0), expected: true),
            RuleCase(text: "12. item", selection: NSRange(location: 4, length: 0), expected: true),
            RuleCase(text: "> quote", selection: NSRange(location: 4, length: 0), expected: true),
            RuleCase(text: "  indented", selection: NSRange(location: 4, length: 0), expected: true),
            RuleCase(text: "\tindented", selection: NSRange(location: 4, length: 0), expected: true),
            RuleCase(text: "a | b", selection: NSRange(location: 0, length: 0), expected: true),
            RuleCase(text: "plain\n\n- item", selection: NSRange(location: 2, length: 0), expected: false),
            RuleCase(text: "plain\n- item", selection: NSRange(location: 2, length: 8), expected: true),
            RuleCase(text: "plain\n- item", selection: NSRange(location: 0, length: 6), expected: true),
            RuleCase(text: "plain\nmore\n- item", selection: NSRange(location: 0, length: 5), expected: false),
            RuleCase(text: "plain\n", selection: NSRange(location: 6, length: 0), expected: false),
            RuleCase(text: "", selection: NSRange(location: 0, length: 0), expected: false),
            RuleCase(text: "\n- item", selection: NSRange(location: 0, length: 0), expected: false),
        ]

        @Test(arguments: ruleCases)
        private func onlyLinesThatCanCarryARuleReachTheCore(_ testCase: RuleCase) {
            let result = KeyRuleFilter.mayHaveKeyRule(in: testCase.selection, text: testCase.text as NSString)

            #expect(result == testCase.expected)
        }

        private struct FenceCase: Sendable {
            let text: String
            let offset: Int
            let expected: Bool
        }

        private static let fenceCases: [FenceCase] = [
            FenceCase(text: "code\n```", offset: 1, expected: true),
            FenceCase(text: "code\n~~~", offset: 1, expected: true),
            FenceCase(text: "code\n  ```swift\n", offset: 1, expected: true),
            FenceCase(text: "code\n> ```", offset: 1, expected: true),
            FenceCase(text: "code\n``", offset: 1, expected: false),
            FenceCase(text: "code\n`~`", offset: 1, expected: false),
            FenceCase(text: "code\ntext", offset: 1, expected: false),
            FenceCase(text: "code", offset: 1, expected: false),
            FenceCase(text: "code\n", offset: 1, expected: false),
            FenceCase(text: "```\ncode", offset: 5, expected: false),
        ]

        @Test(arguments: fenceCases)
        private func aFenceMustStartTheNextLine(_ testCase: FenceCase) {
            let result = KeyRuleFilter.nextLineIsFence(after: testCase.offset, text: testCase.text as NSString)

            #expect(result == testCase.expected)
        }
    }
#endif
