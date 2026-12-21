#if os(macOS)
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualEditChangesTests {
        private struct Edit: Sendable {
            let editedRange: NSRange
            let changeInLength: Int
        }

        private func composed(_ edits: [Edit]) -> VisualEditChanges {
            var changes = VisualEditChanges()
            for edit in edits {
                changes.append(editedRange: edit.editedRange, changeInLength: edit.changeInLength)
            }
            return changes
        }

        private struct Case: Sendable {
            let name: String
            let edits: [Edit]
            // base start, base end, current length
            let expected: [[Int]]
        }

        private static let cases: [Case] = [
            Case(
                name: "an insertion",
                edits: [Edit(editedRange: NSRange(location: 5, length: 2), changeInLength: 2)],
                expected: [[5, 5, 2]]
            ),
            Case(
                name: "a deletion",
                edits: [Edit(editedRange: NSRange(location: 5, length: 0), changeInLength: -3)],
                expected: [[5, 8, 0]]
            ),
            Case(
                name: "a replacement",
                edits: [Edit(editedRange: NSRange(location: 5, length: 4), changeInLength: 1)],
                expected: [[5, 8, 4]]
            ),
            Case(
                name: "typing in a row merges",
                edits: [
                    Edit(editedRange: NSRange(location: 5, length: 1), changeInLength: 1),
                    Edit(editedRange: NSRange(location: 6, length: 1), changeInLength: 1),
                    Edit(editedRange: NSRange(location: 7, length: 1), changeInLength: 1),
                ],
                expected: [[5, 5, 3]]
            ),
            Case(
                name: "typing then deleting what was typed leaves a change that restores nothing",
                edits: [
                    Edit(editedRange: NSRange(location: 5, length: 2), changeInLength: 2),
                    Edit(editedRange: NSRange(location: 5, length: 0), changeInLength: -2),
                ],
                expected: [[5, 5, 0]]
            ),
            Case(
                name: "edits apart stay apart and later ones use the shifted positions",
                edits: [
                    Edit(editedRange: NSRange(location: 2, length: 1), changeInLength: 1),
                    Edit(editedRange: NSRange(location: 11, length: 1), changeInLength: 1),
                ],
                expected: [[2, 2, 1], [10, 10, 1]]
            ),
            Case(
                name: "an edit before shifts the base position of one after",
                edits: [
                    Edit(editedRange: NSRange(location: 11, length: 1), changeInLength: 1),
                    Edit(editedRange: NSRange(location: 2, length: 1), changeInLength: 1),
                ],
                expected: [[2, 2, 1], [11, 11, 1]]
            ),
            Case(
                name: "a deletion across two changes joins them",
                edits: [
                    Edit(editedRange: NSRange(location: 2, length: 1), changeInLength: 1),
                    Edit(editedRange: NSRange(location: 11, length: 1), changeInLength: 1),
                    Edit(editedRange: NSRange(location: 1, length: 0), changeInLength: -11),
                ],
                expected: [[1, 10, 0]]
            ),
        ]

        @Test(arguments: cases)
        private func edits(_ testCase: Case) {
            let changes = composed(testCase.edits)

            #expect(changes.changes.map { [$0.baseStart, $0.baseEnd, $0.currentLength] } == testCase.expected)
        }

        @Test func noEditsMapEveryOffsetToItself() {
            let changes = VisualEditChanges()

            #expect(changes.isEmpty)
            #expect(changes.lengthDelta == 0)
            #expect(changes.baseOffset(forCurrent: 7) == 7)
            #expect(!changes.touches(base: NSRange(location: 0, length: 100)))
            #expect(
                changes.currentRange(coveringBase: NSRange(location: 3, length: 2)) == NSRange(location: 3, length: 2)
            )
        }

        @Test func offsetsMapBothWays() {
            // "0123456789" with "ab" inserted at 4 and "78" deleted
            let changes = composed([
                Edit(editedRange: NSRange(location: 4, length: 2), changeInLength: 2),
                Edit(editedRange: NSRange(location: 9, length: 0), changeInLength: -2),
            ])

            #expect(changes.lengthDelta == 0)
            #expect(changes.baseOffset(forCurrent: 3) == 3)
            #expect(changes.baseOffset(forCurrent: 4) == nil)
            #expect(changes.baseOffset(forCurrent: 5) == nil)
            #expect(changes.baseOffset(forCurrent: 6) == 4)
            #expect(changes.baseOffset(forCurrent: 9) == 9)
            #expect(changes.baseOffset(forCurrent: 8) == 6)
            #expect(
                changes.currentRange(ofUntouched: NSRange(location: 4, length: 3)) == NSRange(location: 6, length: 3)
            )
            #expect(
                changes.currentRange(ofUntouched: NSRange(location: 9, length: 1)) == NSRange(location: 9, length: 1)
            )
        }

        @Test func touchingIncludesTheEdges() {
            let changes = composed([Edit(editedRange: NSRange(location: 5, length: 1), changeInLength: 1)])

            #expect(changes.touches(base: NSRange(location: 3, length: 2)))
            #expect(changes.touches(base: NSRange(location: 5, length: 2)))
            #expect(!changes.touches(base: NSRange(location: 3, length: 1)))
            #expect(!changes.touches(base: NSRange(location: 6, length: 2)))
        }

        @Test func damageExcludesTheEdges() {
            let changes = composed([Edit(editedRange: NSRange(location: 5, length: 1), changeInLength: 1)])

            #expect(changes.damages(base: NSRange(location: 4, length: 2)))
            #expect(!changes.damages(base: NSRange(location: 3, length: 2)))
            #expect(!changes.damages(base: NSRange(location: 5, length: 2)))
        }

        @Test func coveringWidensToWholeChanges() {
            // three characters of the base replaced by one
            let changes = composed([Edit(editedRange: NSRange(location: 5, length: 1), changeInLength: -2)])

            #expect(
                changes.baseRange(coveringCurrent: NSRange(location: 4, length: 2)) == NSRange(location: 4, length: 4)
            )
            #expect(
                changes.currentRange(coveringBase: NSRange(location: 6, length: 4)) == NSRange(location: 5, length: 3)
            )
        }
    }
#endif
