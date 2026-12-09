import Foundation
import Testing

@testable import EMinorCore

struct SwitcherRankingTests {
    private static let base = Date(timeIntervalSince1970: 1_749_988_800)

    @Test func emptyQuerySortsByUpdatedThenPath() throws {
        let ranking = SwitcherRanking([
            try summary("b.md", age: 10),
            try summary("c.md", age: 5),
            try summary("a.md", age: 10),
        ])

        #expect(paths(ranking.rank(SearchQuery(""))) == ["c.md", "a.md", "b.md"])
    }

    @Test func tagFilterIncludesNestedTagsAndCountsAccents() throws {
        let ranking = SwitcherRanking([
            try summary("a.md", tags: ["work/clients"]),
            try summary("b.md", tags: ["work"]),
            try summary("c.md", tags: ["caf\u{E9}"]),
            try summary("d.md"),
        ])

        #expect(Set(paths(ranking.rank(SearchQuery("#work")))) == ["a.md", "b.md"])
        #expect(paths(ranking.rank(SearchQuery("#work/clients"))) == ["a.md"])
        #expect(paths(ranking.rank(SearchQuery("#caf\u{E9}"))) == ["c.md"])
        #expect(ranking.rank(SearchQuery("#cafe")).isEmpty)
    }

    @Test func tagsAndTextWordsCombine() throws {
        let ranking = SwitcherRanking([
            try summary("a.md", title: "Plan", tags: ["work"]),
            try summary("b.md", title: "Plan", tags: ["home"]),
            try summary("c.md", title: "Other", tags: ["work"]),
        ])

        #expect(paths(ranking.rank(SearchQuery("plan #work"))) == ["a.md"])
    }

    @Test func folderOnlyMatchRanksBelowTitleMatch() throws {
        let ranking = SwitcherRanking([
            try summary("projects/zzz.md", title: "Zzz", age: 0),
            try summary("other/a.md", title: "Projects", age: 100),
        ])

        #expect(paths(ranking.rank(SearchQuery("projects"))) == ["other/a.md", "projects/zzz.md"])
    }

    @Test func wordMatchingNeitherTitleNorFolderDropsNote() throws {
        let ranking = SwitcherRanking([
            try summary("work/a.md", title: "Meeting"),
            try summary("home/b.md", title: "Shopping"),
        ])

        #expect(paths(ranking.rank(SearchQuery("meeting"))) == ["work/a.md"])
        #expect(ranking.rank(SearchQuery("xyz")).isEmpty)
    }

    @Test func everyWordMustMatchTitleOrFolder() throws {
        let ranking = SwitcherRanking([
            try summary("work/a.md", title: "Meeting notes"),
            try summary("home/b.md", title: "Meeting"),
            try summary("work/c.md", title: "Budget"),
        ])

        #expect(paths(ranking.rank(SearchQuery("work meet"))) == ["work/a.md"])
        #expect(paths(ranking.rank(SearchQuery("meet notes"))) == ["work/a.md"])
    }

    @Test func tighterMatchRanksFirst() throws {
        let ranking = SwitcherRanking([
            try summary("a.md", title: "m e e t", age: 0),
            try summary("b.md", title: "meeting", age: 100),
        ])

        #expect(paths(ranking.rank(SearchQuery("meet"))) == ["b.md", "a.md"])
    }

    @Test func ignoresCaseAndAccents() throws {
        let ranking = SwitcherRanking([try summary("a.md", title: "Caf\u{E9} Menu")])

        #expect(paths(ranking.rank(SearchQuery("cafe"))) == ["a.md"])
        #expect(paths(ranking.rank(SearchQuery("CAF\u{C9}"))) == ["a.md"])
    }

    @Test func normalisationFormsRankEqually() throws {
        let ranking = SwitcherRanking([
            try summary("b.md", title: "Caf\u{E9}"),
            try summary("a.md", title: "Cafe\u{301}"),
        ])

        // Equal scores and times leave the order to the path
        #expect(paths(ranking.rank(SearchQuery("caf"))) == ["a.md", "b.md"])
    }

    @Test func tiesGoToNewestUpdatedThenPath() throws {
        let ranking = SwitcherRanking([
            try summary("c.md", title: "Note", age: 10),
            try summary("b.md", title: "Note", age: 10),
            try summary("a.md", title: "Note", age: 20),
            try summary("d.md", title: "Note", age: 1),
        ])

        #expect(paths(ranking.rank(SearchQuery("note"))) == ["d.md", "b.md", "c.md", "a.md"])
    }

    @Test func unreadableNoteMatchesItsFilenameTitle() throws {
        let unreadable = NoteSummary(
            path: try NotePath("broken-note.md"),
            data: Data([0xFF, 0xFE, 0x00]),
            attributes: Self.attributes(age: 0)
        )
        let ranking = SwitcherRanking([unreadable])

        #expect(paths(ranking.rank(SearchQuery("broken"))) == ["broken-note.md"])
    }

    @Test func rootNoteHasNoFolderToMatch() throws {
        let ranking = SwitcherRanking([try summary("a.md", title: "Alpha")])

        #expect(ranking.rank(SearchQuery("work")).isEmpty)
    }

    @Test func emptySummariesRankToNothing() {
        #expect(SwitcherRanking([]).rank(SearchQuery("a")).isEmpty)
    }

    @Test func queryOfOnlyAccentsFoldsToNoWordsAndListsEverything() throws {
        let ranking = SwitcherRanking([try summary("a.md", title: "A"), try summary("b.md", title: "B")])

        #expect(Set(paths(ranking.rank(SearchQuery("\u{301}")))) == ["a.md", "b.md"])
    }

    @Test func titleIsMatchedOnlyWithinItsFirst512Scalars() throws {
        let filler = String(repeating: "x", count: FuzzyMatch.textLimit)
        let ranking = SwitcherRanking([try summary("a.md", title: filler + "needle")])

        #expect(ranking.rank(SearchQuery("needle")).isEmpty)
        #expect(paths(ranking.rank(SearchQuery("xxx"))) == ["a.md"])
    }

    @Test func eachWordMayMatchTitleOrFolderAndScoresAdd() throws {
        let ranking = SwitcherRanking([
            try summary("work/a.md", title: "Budget", age: 100),
            try summary("work/b.md", title: "Budget plan", age: 0),
        ])

        // "work" matches only the folder, "bud" only the title
        #expect(Set(paths(ranking.rank(SearchQuery("work bud")))) == ["work/a.md", "work/b.md"])
        #expect(ranking.rank(SearchQuery("work bud zzz")).isEmpty)
    }

    @Test func withoutTextWordsPinnedNotesComeFirstEachGroupNewestFirst() throws {
        let ranking = SwitcherRanking([
            try summary("a.md", age: 1),
            try summary("b.md", age: 50, pinned: true),
            try summary("c.md", age: 2),
            try summary("d.md", age: 40, pinned: true),
            try summary("e.md", tags: ["work"], age: 40, pinned: true),
        ])

        #expect(paths(ranking.rank(SearchQuery(""))) == ["d.md", "e.md", "b.md", "a.md", "c.md"])
        #expect(paths(ranking.rank(SearchQuery("#work"))) == ["e.md"])
    }

    @Test func withTextWordsPinnedStateDoesNotChangeTheOrder() throws {
        let ranking = SwitcherRanking([
            try summary("a.md", title: "Note", age: 10, pinned: true),
            try summary("b.md", title: "Note", age: 1),
            try summary("c.md", title: "N o t e", age: 0, pinned: true),
        ])

        #expect(paths(ranking.rank(SearchQuery("note"))) == ["b.md", "a.md", "c.md"])
    }

    private func paths(_ summaries: [NoteSummary]) -> [String] {
        summaries.map(\.path.description)
    }

    private static func attributes(age: TimeInterval) -> FileAttributes {
        FileAttributes(modified: base.addingTimeInterval(-age), birth: nil, identity: nil)
    }

    private func summary(
        _ path: String,
        title: String = "Note",
        tags: [String] = [],
        age: TimeInterval = 0,
        pinned: Bool = false
    ) throws -> NoteSummary {
        var lines: [String] = []
        if !tags.isEmpty { lines.append("tags: [\(tags.joined(separator: ", "))]") }
        if pinned { lines.append("pinned: true") }
        let frontmatter = lines.isEmpty ? "" : "---\n\(lines.joined(separator: "\n"))\n---\n"
        let text = "\(frontmatter)# \(title)\n"
        return NoteSummary(path: try NotePath(path), data: Data(text.utf8), attributes: Self.attributes(age: age))
    }
}
