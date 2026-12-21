import Foundation
import Testing

@testable import EMinorCore

struct VisualDisplayTests {
    // One character per UTF-16 unit: shown as typed, hidden `_`, left out `~`, collapsed `^`, a checkbox `@`, an
    // image `I`, a grid `#`, a substitute as itself
    private func picture(_ body: String, revealed: Set<VisualID> = []) -> String {
        let display = MarkdownStyler().style(body).display
        var result = ""
        let units = Array(body.utf16)
        for run in display.runs(in: NSRange(location: 0, length: units.count), revealed: revealed) {
            switch run.state {
            case .shown:
                let slice = Array(units[run.range.location..<NSMaxRange(run.range)])
                result += String(decoding: slice, as: UTF16.self)
            case .hidden:
                result += String(repeating: "_", count: run.range.length)
            case .substituted(let character):
                result += String(repeating: String(character), count: run.range.length)
            case .replaced(.checkbox):
                result += "@"
            case .replaced(.image):
                result += "I"
            case .replaced(.grid):
                result += "#"
            case .leftOut:
                result += String(repeating: "~", count: run.range.length)
            case .collapsedLine:
                result += String(repeating: "^", count: run.range.length)
            }
        }
        return result
    }

    @Test(arguments: [
        ("**b**", "__b__"),
        ("*e*", "_e_"),
        ("~~s~~", "__s__"),
        ("`c`", "_c_"),
        ("[t](u)", "_t____"),
        ("<http://x>", "_http://x_"),
        ("[t][r]\n\n[r]: u", "_t____\n\n[r]: u"),
        ("![a](u)", "I_a____"),
        ("# h", "__h"),
        ("## h ##", "___h___"),
        ("a\n===", "a\n___"),
        ("> a", "__a"),
        ("---", "___"),
        ("- a", "• a"),
        ("* a", "• a"),
        ("+ a", "• a"),
        ("- [ ] a", "@____ a"),
        ("- [x] a", "@____ a"),
        ("1. a", "1. a"),
        ("plain text", "plain text"),
    ])
    func eachElementKindHidesItsMarkers(_ body: String, _ expected: String) {
        #expect(picture(body) == expected)
    }

    @Test func bulletsAreSubstitutedByLevelRepeatingFromTheFourth() {
        let body = "- a\n  - b\n    - c\n      - d\n        - e"
        let display = MarkdownStyler().style(body).display
        let bullets = ["•", "◦", "▪", "•", "◦"].map { CharacterState.substituted(Character($0)) }
        let offsets = [0, 6, 14, 24, 36]
        #expect(offsets.map { display.state(at: $0) } == bullets)
    }

    @Test func imageAndCheckboxSymbolsSitOnTheirFirstCharacter() throws {
        let body = "![a](u) - [x] b"
        let styling = MarkdownStyler().style(body)
        #expect(styling.display.state(at: 0) == .replaced(.image))
        #expect(styling.display.state(at: 1) == .hidden)
        #expect(styling.display.state(at: 2) == .shown)
        let task = MarkdownStyler().style("- [x] b")
        let checkbox = try #require(task.checkboxes.first)
        #expect(task.display.state(at: 0) == .replaced(.checkbox(checkbox)))
        #expect(task.display.state(at: 1) == .hidden)
        #expect(task.display.state(at: 4) == .hidden)
        #expect(task.display.state(at: 5) == .shown)
    }

    @Test func revealingAnElementShowsOnlyItsOwnMarkers() throws {
        let body = "# **b**"
        let elements = MarkdownStyler().style(body).visual.elements
        let heading = try #require(elements.first { $0.kind == .heading(level: 1) })
        let strong = try #require(elements.first { $0.kind == .strong })
        #expect(picture(body) == "____b__")
        #expect(picture(body, revealed: [heading.id]) == "# __b__")
        #expect(picture(body, revealed: [strong.id]) == "__**b**")
        #expect(picture(body, revealed: [heading.id, strong.id]) == body)
    }

    @Test func aRevealedTaskShowsItsBracketsAndSource() throws {
        let body = "- [ ] a"
        let item = try #require(MarkdownStyler().style(body).visual.elements.first)
        #expect(picture(body, revealed: [item.id]) == body)
    }

    // MARK: Tables

    @Test(arguments: [
        ("| a |\n|---|\n| 1 |\n", "#____\n~~~~~~^^^^^^"),
        ("| a |\n|---|\n| 1 |", "#____\n~~~~~~~~~~~"),
        ("| a |\n|---|\n| 1 |\n\ntext", "#____\n~~~~~~~~~~~~\ntext"),
        ("| a |\r\n|---|\r\n| 1 |\r\n", "#____\r\n~~~~~~~^^^^^^^"),
        ("| a |\n|---|\n", "#____\n^^^^^^"),
        ("x\n\n| a |\n|---|\n| 1 |\n| 2 |\n", "x\n\n#____\n~~~~~~~~~~~~^^^^^^"),
    ])
    func aCollapsedTableIsAGridOnItsFirstLine(_ body: String, _ expected: String) {
        #expect(picture(body) == expected)
    }

    @Test func aRevealedTableShowsEveryLine() throws {
        let body = "| a |\n|---|\n| 1 |\n"
        let table = try #require(MarkdownStyler().style(body).visual.blocks.first)
        #expect(picture(body, revealed: [table.id]) == body)
    }

    // MARK: Code blocks

    @Test(arguments: [
        ("```\nx\n```\n", "~~~~x\n^^^^"),
        ("```\nx\n```", "~~~~x\n~~~"),
        ("```\nx\n```\n\ny", "~~~~x\n~~~~\ny"),
        ("```swift\nx\ny\n```\n", "~~~~~~~~~x\ny\n^^^^"),
        ("```\nx", "~~~~x"),
        ("```\n```\n", "```\n```\n"),
        ("```", "```"),
        ("```\nx\n```\r\n", "~~~~x\n^^^^^"),
        ("a\n\n~~~\ncode\n~~~\n", "a\n\n~~~~code\n^^^^"),
    ])
    func aCollapsedCodeBlockLeavesOutItsFences(_ body: String, _ expected: String) {
        #expect(picture(body) == expected)
    }

    @Test func aRevealedCodeBlockShowsItsFences() throws {
        let body = "```\nx\n```\n"
        let block = try #require(MarkdownStyler().style(body).visual.blocks.first)
        #expect(picture(body, revealed: [block.id]) == body)
    }

    @Test func sourceOnlyConstructsAreAlwaysShown() {
        #expect(picture("**a\\*b**") == "__a\\*b__")
        #expect(picture("<b>**x**</b>") == "<b>__x__</b>")
        #expect(picture("[a]: u\n\n**x**") == "[a]: u\n\n__x__")
        #expect(picture("    **x**") == "    **x**")
    }

    @Test func anElementWithoutVisibleContentShowsItsSource() {
        #expect(picture("**** a") == "**** a")
        #expect(picture("# \n") == "# \n")
        #expect(picture("[](u)") == "[](u)")
    }

    @Test func emphasisInsideAQuoteInsideAListKeepsEachMarkerPair() {
        #expect(picture("- > **b**") == "• ____b__")
    }

    @Test func markersAreHiddenInsideTheLinesOfAQuotedCodeBlock() {
        #expect(picture("> ```\n> x\n> ```\n") == "~~~~~~__x\n^^^^^^")
    }

    @Test func aFenceOpenedOnAListItemLineKeepsTheBullet() {
        #expect(picture("- ```swift\n  x\n  ```\n") == "• ~~~~~~~~~  x\n^^^^^^")
    }

    @Test func aTableInsideAQuoteShowsTheQuoteMarkerOfEveryLine() {
        let body = "> | a |\n> |---|\n> | 1 |\n"
        #expect(picture(body) == body)
    }

    @Test func aSymbolOverASurrogatePairHidesItsSecondUnit() {
        let display = MarkdownStyler().style("😀 | a |\n--|--\n1 | 2\n").display
        #expect(display.state(at: 0) == .replaced(.grid(.block(.table, ordinal: 0))))
        #expect(display.state(at: 1) == .hidden)
        #expect(display.state(at: 2) == .hidden)
    }

    @Test func offsetsOutsideTheBodyAreShown() {
        let display = MarkdownStyler().style("**a**").display
        #expect(display.state(at: -1) == .shown)
        #expect(display.state(at: 5) == .shown)
        #expect(display.state(at: 100) == .shown)
    }

    @Test func runsOfASubrangeAreClipped() {
        let display = MarkdownStyler().style("x **b** y").display
        let runs = display.runs(in: NSRange(location: 3, length: 3))
        #expect(
            runs == [
                .init(range: NSRange(location: 3, length: 1), state: .hidden),
                .init(range: NSRange(location: 4, length: 1), state: .shown),
                .init(range: NSRange(location: 5, length: 1), state: .hidden),
            ]
        )
    }

    // MARK: Where the cursor starts

    @Test(arguments: [
        ("# title", 2),
        ("## title", 3),
        ("- [ ] task", 6),
        ("- item", 2),
        ("**bold** x", 2),
        ("> quote", 2),
        ("> - item", 4),
        ("plain", 0),
        ("", 0),
        ("```\ncode\n```\n", 4),
        ("```swift\nlet x\n```", 9),
        ("| head | b |\n|---|---|\n| 1 | 2 |\n", 2),
        ("|head|b|\n|---|---|\n", 1),
        ("a | b\n--|--\n1 | 2\n", 0),
        ("---\ntext", 0),
        ("**** x", 0),
        ("\n# later", 0),
    ])
    func visibleTextStartIsAfterTheLeadingMarkers(_ body: String, _ expected: Int) {
        #expect(MarkdownStyler().style(body).display.visibleTextStart == expected)
    }
}
