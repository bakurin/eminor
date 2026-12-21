#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct StylingApplicationTests {
        private struct Case: Sendable {
            let generation: Int
            let current: Int
            let hasMarkedText: Bool
            let runsEnd: Int
            let storageLength: Int
            let expected: Bool
        }

        @Test(arguments: [
            Case(generation: 3, current: 3, hasMarkedText: false, runsEnd: 10, storageLength: 10, expected: true),
            Case(generation: 2, current: 3, hasMarkedText: false, runsEnd: 10, storageLength: 10, expected: false),
            Case(generation: 3, current: 3, hasMarkedText: true, runsEnd: 10, storageLength: 10, expected: false),
            Case(generation: 3, current: 3, hasMarkedText: false, runsEnd: 9, storageLength: 10, expected: false),
            Case(generation: 3, current: 3, hasMarkedText: false, runsEnd: 11, storageLength: 10, expected: false),
            Case(generation: 3, current: 3, hasMarkedText: false, runsEnd: 0, storageLength: 0, expected: true),
        ])
        private func canApplyRequiresCurrentTextAndMatchingLength(_ testCase: Case) {
            #expect(
                StylingApplication.canApply(
                    generation: testCase.generation,
                    current: testCase.current,
                    hasMarkedText: testCase.hasMarkedText,
                    runsEnd: testCase.runsEnd,
                    storageLength: testCase.storageLength
                ) == testCase.expected
            )
        }

        private static let runs = [
            StyleRun(range: NSRange(location: 0, length: 4), kinds: .heading1),
            StyleRun(range: NSRange(location: 4, length: 3), kinds: []),
            StyleRun(range: NSRange(location: 7, length: 5), kinds: [.strong, .link]),
        ]

        private struct CaretCase: Sendable {
            let caret: Int
            let expected: SpanKinds
        }

        private static let caretCases: [CaretCase] = [
            CaretCase(caret: 0, expected: []), CaretCase(caret: 1, expected: .heading1),
            CaretCase(caret: 4, expected: .heading1), CaretCase(caret: 5, expected: []),
            CaretCase(caret: 7, expected: []), CaretCase(caret: 8, expected: [.strong, .link]),
            CaretCase(caret: 12, expected: [.strong, .link]), CaretCase(caret: 13, expected: []),
            CaretCase(caret: -1, expected: []),
        ]

        @Test(arguments: caretCases)
        private func typingInheritsTheKindsOfTheCharacterBeforeTheCaret(_ testCase: CaretCase) {
            #expect(StylingApplication.typingKinds(runs: Self.runs, caret: testCase.caret) == testCase.expected)
        }

        @Test func typingKindsWithoutRunsAreEmpty() {
            #expect(StylingApplication.typingKinds(runs: [], caret: 3).isEmpty)
        }

        @Test func stylingApplicationGivesTheShiftedRunsOfAnOlderParse() {
            var edited = EditedText("plain\n")
            edited.insert("**bold**", at: 5)
            edited.insert("!", at: 14)
            edited.land(generation: 1)

            let runs = StylingApplication.shiftedRuns(
                of: edited.model,
                hasMarkedText: false,
                storageLength: edited.length
            )

            #expect(runs == edited.model.shiftedRuns())
            #expect(!(runs?.isEmpty ?? true))
        }

        @Test func stylingApplicationWritesNothingWhileTextIsMarkedOrTheLengthDiffers() {
            var edited = EditedText("plain\n")
            edited.insert("x", at: 5)

            #expect(
                StylingApplication.shiftedRuns(of: edited.model, hasMarkedText: true, storageLength: edited.length)
                    == nil
            )
            #expect(
                StylingApplication.shiftedRuns(of: edited.model, hasMarkedText: false, storageLength: edited.length + 1)
                    == nil
            )
            #expect(StylingApplication.shiftedRuns(of: VisualModel(), hasMarkedText: false, storageLength: 0) == nil)
        }
    }
#endif
