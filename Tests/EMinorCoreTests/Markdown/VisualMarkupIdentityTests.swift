import Foundation
import Testing

@testable import EMinorCore

struct VisualMarkupIdentityTests {
    private func markup(_ body: String) -> VisualMarkup {
        MarkdownStyler().style(body).visual
    }

    private func blockIDs(_ body: String) -> [VisualID] {
        markup(body).blocks.map(\.id)
    }

    @Test(arguments: [
        ("- a\n- b\n", "- a\n- bb\n"),
        ("- a\n- b\n", "- a\n- b\n- c\n"),
        ("- a\n- b\n", "- a\n"),
        ("```\nx\n```\n", "```\nxy\n```\n"),
        ("```\nx\n```\n", "```\nx\n\n```\n"),
        ("| a |\n|---|\n| 1 |\n", "| ab |\n|---|\n| 1 |\n"),
        ("| a |\n|---|\n| 1 |\n", "| a |\n|---|\n| 1 |\n| 2 |\n"),
        ("> q\n> r\n", "> q\n> r\n> s\n"),
    ])
    func typingInsideABlockKeepsItsID(before: String, after: String) {
        #expect(blockIDs(before) == blockIDs(after).prefix(blockIDs(before).count).map { $0 })
    }

    @Test func editsElsewhereKeepBlockIDs() {
        let before = "intro\n\n| a |\n|---|\n| 1 |\n\n```\ncode\n```\n"
        let after = "a longer intro with **bold**\n\n| a |\n|---|\n| 1 |\n\n```\ncode\n```\n\ntail"
        #expect(blockIDs(before) == blockIDs(after))
        #expect(blockIDs(before) == [.block(.table, ordinal: 0), .block(.code, ordinal: 0)])
    }

    @Test func aNewTableAboveShiftsTheOrdinalsBelow() {
        let before = "| a |\n|---|\n| 1 |\n"
        let after = "| n |\n|---|\n| 0 |\n\n| a |\n|---|\n| 1 |\n"
        #expect(blockIDs(before) == [.block(.table, ordinal: 0)])
        #expect(blockIDs(after) == [.block(.table, ordinal: 0), .block(.table, ordinal: 1)])
    }

    @Test func elementsInABlockCountAmongThatBlocksElements() {
        let ids = markup("**top**\n\n- *a* and `b`\n- [c](u)\n\n> **q**\n\n*after*\n").elements.map(\.id)
        #expect(
            ids == [
                .topLevelElement(ordinal: 0),
                .element(inBlock: .list, blockOrdinal: 0, ordinal: 0),
                .element(inBlock: .list, blockOrdinal: 0, ordinal: 1),
                .element(inBlock: .list, blockOrdinal: 0, ordinal: 2),
                .element(inBlock: .list, blockOrdinal: 0, ordinal: 3),
                .element(inBlock: .list, blockOrdinal: 0, ordinal: 4),
                .element(inBlock: .quote, blockOrdinal: 0, ordinal: 0),
                .element(inBlock: .quote, blockOrdinal: 0, ordinal: 1),
                .topLevelElement(ordinal: 1),
            ]
        )
    }

    @Test func elementIDsInsideABlockAreStableUnderEditsInOtherBlocks() {
        let before = "- *a* and `b`\n\n> **q**\n"
        let after = "intro **x**\n\n- *a* and `b`\n\n> **q** and *r*\n\n```\ncode\n```\n"
        func listIDs(_ body: String) -> [VisualID] {
            markup(body).elements.map(\.id).filter {
                if case .element(.list, _, _) = $0 { true } else { false }
            }
        }
        #expect(listIDs(before) == listIDs(after))
        #expect(!listIDs(before).isEmpty)
    }

    struct ChangeCase: Sendable, CustomTestStringConvertible {
        let before: String
        let after: String
        let removed: Int
        let added: Int
        var testDescription: String { "\(before.debugDescription) -> \(after.debugDescription)" }
    }

    @Test(arguments: [
        ChangeCase(
            before: "text\n\n| a |\n|---|\n| 1 |\n",
            after: "longer text\n\n| a |\n|---|\n| 1 |\n",
            removed: 0,
            added: 0
        ),
        ChangeCase(before: "| a |\n|---|\n| 1 |\n", after: "| a |\n|---|\n| 2 |\n", removed: 1, added: 1),
        ChangeCase(before: "| a |\n|---|\n| 1 |\n", after: "| a |\n|---|\n| 1 |\nmore\n", removed: 1, added: 1),
        ChangeCase(before: "| a |\n|---|\n| 1 |\n\nx\n", after: "| a |\n|---|\n| 1 |\nx\n", removed: 1, added: 1),
        ChangeCase(before: "```\nx\n```\n", after: "```\nx\n", removed: 1, added: 1),
        ChangeCase(before: "```\nx\n", after: "```\nx\n```\n", removed: 1, added: 1),
        ChangeCase(before: "```\nx\n```\n", after: "```\nxy\n```\n", removed: 1, added: 1),
        ChangeCase(before: "```\nx\n```\n", after: "```\nx\n```\n\ntail", removed: 1, added: 1),
        ChangeCase(before: "```\nx\n```\n\na", after: "```\nx\n```\n\nlonger tail", removed: 0, added: 0),
        ChangeCase(
            before: "| a |\n|---|\n| 1 |\n\n| b |\n|---|\n| 2 |\n",
            after: "| n |\n|---|\n| 0 |\n\n| a |\n|---|\n| 1 |\n\n| b |\n|---|\n| 2 |\n",
            removed: 0,
            added: 1
        ),
        ChangeCase(before: "| a |\n|---|\n| 1 |\n", after: "plain\n", removed: 1, added: 0),
        ChangeCase(before: "- a\n- b\n", after: "- a\n- b\n- c\n", removed: 0, added: 0),
    ])
    func changedBlocks(_ testCase: ChangeCase) {
        let changes = VisualMarkup.changedBlocks(from: markup(testCase.before), to: markup(testCase.after))
        #expect(changes.removed.count == testCase.removed)
        #expect(changes.added.count == testCase.added)
        #expect(changes.isEmpty == (testCase.removed + testCase.added == 0))
    }

    @Test func aTableAddedAboveManyReportsOnlyTheNewOne() {
        let table = "| a |\n|---|\n| 1 |\n\n"
        let changes = VisualMarkup.changedBlocks(
            from: markup(String(repeating: table, count: 20)),
            to: markup("| n |\n|---|\n| 0 |\n\n" + String(repeating: table, count: 20))
        )
        #expect(changes.removed.isEmpty)
        #expect(changes.added.count == 1)
        #expect(changes.added[0].id == .block(.table, ordinal: 0))
    }
}
