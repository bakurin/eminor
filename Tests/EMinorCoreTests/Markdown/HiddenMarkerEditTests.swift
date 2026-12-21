import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct HiddenMarkerEditTests {
    private struct Outcome: Equatable {
        let body: String
        let selection: NSRange
    }

    private func apply(_ result: EditResult, to body: String) -> Outcome {
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return Outcome(body: text as String, selection: result.selection)
    }

    private func range(_ location: Int, _ length: Int) -> NSRange {
        NSRange(location: location, length: length)
    }

    private func bold(at start: Int, length: Int, isHidden: Bool) -> MarkerPair {
        MarkerPair(
            opening: range(start, 2),
            closing: range(start + length - 2, 2),
            isHidden: isHidden
        )
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        let range: NSRange
        let replacement: String
        let kind: EditKind
        let pairs: [MarkerPair]
        let expectedBody: String?
        let expectedSelection: Int

        var testDescription: String { name }
    }

    private static func boldPair(at start: Int, length: Int, isHidden: Bool) -> MarkerPair {
        MarkerPair(
            opening: NSRange(location: start, length: 2),
            closing: NSRange(location: start + length - 2, length: 2),
            isHidden: isHidden
        )
    }

    private static let hiddenBold = [boldPair(at: 0, length: 8, isHidden: true)]
    private static let visibleBold = [boldPair(at: 0, length: 8, isHidden: false)]

    private static func edit(
        _ name: String,
        _ body: String,
        _ location: Int,
        _ length: Int,
        _ replacement: String = "",
        kind: EditKind = .delete,
        pairs: [MarkerPair],
        gives expectedBody: String?,
        selection: Int = 0
    ) -> Case {
        Case(
            name: name,
            body: body,
            range: NSRange(location: location, length: length),
            replacement: replacement,
            kind: kind,
            pairs: pairs,
            expectedBody: expectedBody,
            expectedSelection: selection
        )
    }

    @Test(arguments: [
        edit("delete bo of bold", "**bold**", 0, 4, pairs: hiddenBold, gives: "**ld**", selection: 2),
        edit(
            "type over bo of bold",
            "**bold**",
            0,
            4,
            "X",
            kind: .typing,
            pairs: hiddenBold,
            gives: "**Xld**",
            selection: 3
        ),
        edit(
            "delete the end and the closing marker",
            "**bold**",
            4,
            4,
            pairs: hiddenBold,
            gives: "**bo**",
            selection: 4
        ),
        edit("cut behaves as delete", "**bold**", 0, 4, kind: .cut, pairs: hiddenBold, gives: "**ld**", selection: 2),
        edit("paste is ordinary", "**bold**", 0, 4, "X", kind: .paste, pairs: hiddenBold, gives: nil),
        edit("whole text of a hidden pair", "**bold**", 2, 4, pairs: hiddenBold, gives: "", selection: 0),
        edit("whole text of a revealed pair", "**bold**", 2, 4, pairs: visibleBold, gives: "", selection: 0),
        edit("whole pair selected", "**bold**", 0, 8, pairs: hiddenBold, gives: "", selection: 0),
        edit("revealed pair is ordinary text", "**bold**", 0, 4, pairs: visibleBold, gives: nil),
        edit("edit inside the text", "**bold**", 3, 2, pairs: hiddenBold, gives: nil),
        edit("typing over the whole text", "**bold**", 2, 4, "x", kind: .typing, pairs: hiddenBold, gives: nil),
        edit("insertion", "**bold**", 4, 0, "x", kind: .typing, pairs: hiddenBold, gives: nil),
        edit(
            "empty pair is removed with its text",
            "a **bold** b",
            4,
            4,
            pairs: [boldPair(at: 2, length: 8, isHidden: true)],
            gives: "a  b",
            selection: 2
        ),
        edit(
            "nested pairs both go",
            "***x***",
            3,
            1,
            pairs: [
                MarkerPair(
                    opening: NSRange(location: 0, length: 1),
                    closing: NSRange(location: 6, length: 1),
                    isHidden: true
                ),
                MarkerPair(
                    opening: NSRange(location: 1, length: 2),
                    closing: NSRange(location: 4, length: 2),
                    isHidden: true
                ),
            ],
            gives: "",
            selection: 0
        ),
        edit(
            "selection from outside keeps the marker and types outside",
            "x**bold**",
            0,
            5,
            "Y",
            kind: .typing,
            pairs: [boldPair(at: 1, length: 8, isHidden: true)],
            gives: "Y**ld**",
            selection: 1
        ),
    ])
    func hiddenMarkerEdits(_ testCase: Case) {
        let result = HiddenMarkerEdit.edits(
            for: TextEdit(range: testCase.range, replacement: testCase.replacement),
            kind: testCase.kind,
            pairs: testCase.pairs
        )
        guard let expectedBody = testCase.expectedBody else {
            #expect(result == nil)
            return
        }
        guard let result else {
            Issue.record("expected an edit")
            return
        }
        let outcome = apply(result, to: testCase.body)
        expectSameBytes(outcome.body, expectedBody)
        #expect(outcome.selection == NSRange(location: testCase.expectedSelection, length: 0))
    }

    @Test func editsAreAscendingAndDoNotOverlap() {
        let result = HiddenMarkerEdit.edits(
            for: TextEdit(range: range(2, 4), replacement: ""),
            kind: .delete,
            pairs: [bold(at: 0, length: 8, isHidden: true)]
        )
        let edits = result?.edits ?? []
        #expect(edits.count == 1)
        for (previous, next) in zip(edits, edits.dropFirst()) {
            #expect(NSMaxRange(previous.range) < next.range.location)
        }
    }

    @Test(arguments: [
        ("- item", 2, "item", 0),
        ("  - item", 4, "  item", 2),
        ("1. item", 3, "item", 0),
        ("10) item", 4, "item", 0),
        ("- [ ] task", 6, "task", 0),
        ("- [x] done", 6, "done", 0),
        ("- [X] done", 6, "done", 0),
        ("> - quoted", 4, "> quoted", 2),
        ("> > 1. quoted", 7, "> > quoted", 4),
        ("text\n- b", 7, "text\nb", 5),
        ("- a\n  - b", 8, "- a\n  b", 6),
        ("- a\r\n- b", 7, "- a\r\nb", 5),
        ("- a\r\n- b\r\n", 2, "a\r\n- b\r\n", 0),
        ("- a\r\n- b\r\n", 7, "- a\r\nb\r\n", 5),
        ("1. a\r\n2. b\r\n", 3, "a\r\n2. b\r\n", 0),
        ("- [ ] a\r\n- b", 6, "a\r\n- b", 0),
        ("```\r\ncode\r\n```\r\n- a\r\n- b", 18, "```\r\ncode\r\n```\r\na\r\n- b", 16),
        ("😀\n- a", 5, "😀\na", 3),
        ("-   spaced", 4, "spaced", 0),
        ("- ", 2, "", 0),
        ("- a\n- ", 6, "- a\n", 4),
        ("- [ ] ", 6, "", 0),
        ("- a\n\n    - b", 11, "- a\n\n    b", 9),
        ("- a\nlazy\n    - b\n", 15, "- a\nlazy\n    b\n", 13),
        ("- a\nlazy\r\n    - b", 16, "- a\nlazy\r\n    b", 14),
        ("- a\n  more\nlazy\n\n    - b", 23, "- a\n  more\nlazy\n\n    b", 21),
        ("- a\n\n  para\nlazy\n    - b", 23, "- a\n\n  para\nlazy\n    b", 21),
    ])
    func itemMarkerBackspace(_ body: String, _ offset: Int, _ expected: String, _ selection: Int) {
        guard let result = HiddenMarkerEdit.itemMarkerBackspace(at: offset, body: body) else {
            Issue.record("expected an edit for \(body.debugDescription)")
            return
        }
        let outcome = apply(result, to: body)
        expectSameBytes(outcome.body, expected)
        #expect(outcome.selection == NSRange(location: selection, length: 0))
    }

    @Test(arguments: [
        ("1. a\n2. b\n3. c", 8, "1. a\nb\n2. c", 5),
        ("1. a\n2. b\n3. c\n4. d", 3, "a\n2. b\n3. c\n4. d", 0),
        ("1. a\n2. b\n3. c\n4. d", 13, "1. a\n2. b\nc\n3. d", 10),
        ("5. a\n6. b\n7. c", 8, "5. a\nb\n6. c", 5),
        ("1. a\n1. b\n1. c", 8, "1. a\nb\n1. c", 5),
        ("1. a\n2. b\n\n3. c", 8, "1. a\nb\n\n2. c", 5),
        ("1. a\n   - x\n2. b\n3. c", 15, "1. a\n   - x\nb\n2. c", 12),
        ("1. a\n   1. x\n   2. y\n   3. z\n2. b", 19, "1. a\n   1. x\n   y\n   2. z\n2. b", 16),
        ("1. a\n   1. x\n   2. y\n2. b", 11, "1. a\n   x\n   2. y\n2. b", 8),
        ("- a\n1. b\n2. c", 7, "- a\nb\n2. c", 4),
        ("> 1. a\n> 2. b\n> 3. c", 12, "> 1. a\n> b\n> 2. c", 9),
    ])
    func itemMarkerBackspaceRenumbersTheItemsAfter(_ body: String, _ offset: Int, _ expected: String, _ selection: Int)
    {
        guard let result = HiddenMarkerEdit.itemMarkerBackspace(at: offset, body: body) else {
            Issue.record("expected an edit for \(body.debugDescription)")
            return
        }
        let outcome = apply(result, to: body)
        expectSameBytes(outcome.body, expected)
        #expect(outcome.selection == NSRange(location: selection, length: 0))
    }

    @Test(arguments: [
        ("- item", 3),
        ("- item", 0),
        ("- item", 1),
        ("item", 0),
        ("-item", 1),
        ("---", 3),
        ("- - -", 2),
        ("* * *", 2),
        ("```\n- a\n```", 6),
        ("~~~\n1. a\n~~~", 7),
        ("> ```\n> - a\n> ```", 10),
        ("- a\n", 4),
        ("", 0),
        ("1234567890. a", 12),
        ("- ```\n  - a\n  ```", 10),
        ("    - a", 6),
        ("text\n\n    - a", 12),
        ("- a\n\npara\n\n    - b", 17),
        ("- a\n\npara\n    - b", 16),
        ("- a\n# h\n    - b", 14),
        ("- a\n***\n    - b", 14),
        ("- a\n> q\n    - b", 14),
        ("- a\nlazy\n\npara\n    - b", 21),
        ("- a\n \npara\n    - b", 17),
        ("\t- a", 3),
    ])
    func itemMarkerBackspaceDoesNotApply(_ body: String, _ offset: Int) {
        #expect(HiddenMarkerEdit.itemMarkerBackspace(at: offset, body: body) == nil)
    }

    @Test(arguments: [
        ("```\n```\n- a", 10),
        ("````\n```\n````\n- a", 16),
        ("```\ncode\n```\n\n- a", 16),
        ("    ```\n- a", 10),
    ])
    func itemMarkerBackspaceAfterAClosedFence(_ body: String, _ offset: Int) {
        #expect(HiddenMarkerEdit.itemMarkerBackspace(at: offset, body: body) != nil)
    }

    @Test func itemMarkerBackspaceInsideAnOpenFenceOfLongerRun() {
        let body = "````\n```\n- a"
        #expect(HiddenMarkerEdit.itemMarkerBackspace(at: 12, body: body) == nil)
    }

    private func inlinePairs(of body: String) -> [MarkerPair] {
        MarkdownStyler().style(body).visual.elements.compactMap { element in
            guard element.kind.isInline, !element.showsSource, let opening = element.markerRanges.first,
                let closing = element.markerRanges.last, element.markerRanges.count >= 2
            else {
                return nil
            }
            return MarkerPair(opening: opening, closing: closing, isHidden: true)
        }
    }

    @Test(arguments: Array(0..<300))
    func randomDeletionsGiveOrderedEditsAndASelectionInsideTheResult(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed))
        var body = ""
        for _ in 0..<Int.random(in: 1...30, using: &generator) {
            body += MarkdownStylerRobustnessTests.fragments.randomElement(using: &generator) ?? ""
        }
        let length = body.utf16.count
        guard length > 0 else {
            return
        }
        let pairs = inlinePairs(of: body)
        for _ in 0..<5 {
            let start = Int.random(in: 0..<length, using: &generator)
            let range = range(start, Int.random(in: 1...min(8, length - start), using: &generator))
            let kind: EditKind = Bool.random(using: &generator) ? .delete : .typing
            let replacement = kind == .typing ? "a" : ""
            let result = HiddenMarkerEdit.edits(
                for: TextEdit(range: range, replacement: replacement),
                kind: kind,
                pairs: pairs.filter { NSIntersectionRange(range, NSUnionRange($0.opening, $0.closing)).length > 0 }
            )
            guard let result else {
                continue
            }
            for edit in result.edits {
                #expect(NSMaxRange(edit.range) <= length, "seed \(seed)")
            }
            for (previous, next) in zip(result.edits, result.edits.dropFirst()) {
                #expect(NSMaxRange(previous.range) <= next.range.location, "seed \(seed)")
            }
            let outcome = apply(result, to: body)
            #expect(NSMaxRange(outcome.selection) <= outcome.body.utf16.count, "seed \(seed)")
            #expect(outcome.body.utf16.count <= length || kind == .typing, "seed \(seed)")
        }
    }

    @Test(arguments: ["**", "*", "_", "~~", "`"], ["a", "ab c", "😀", "e\u{301}"])
    func deletingAllTheTextOfAPairRemovesItsMarkers(marker: String, content: String) {
        let body = "x \(marker)\(content)\(marker) y"
        let pairs = inlinePairs(of: body)
        #expect(pairs.count == 1)
        let start = 2 + marker.utf16.count
        let result = HiddenMarkerEdit.edits(
            for: TextEdit(range: range(start, content.utf16.count), replacement: ""),
            kind: .delete,
            pairs: pairs
        )
        let outcome = result.map { apply($0, to: body) }
        expectSameBytes(outcome?.body ?? "", "x  y")
        let remaining = MarkdownStyler().style(outcome?.body ?? "").visual.elements.filter { $0.kind.isInline }
        #expect(remaining.isEmpty)
    }
}
