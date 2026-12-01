import EMinorTestSupport
import Testing

@testable import EMinorCore

struct FolderChangeTests {
    private func paths(_ change: FolderChange) -> [String]? {
        guard case .notes(let set) = change else {
            return nil
        }
        return set.map(\.description).sorted()
    }

    @Test(arguments: [
        ("a.md", ["a.md"]),
        ("work/clients/a.md", ["work/clients/a.md"]),
        ("A.MD", ["A.MD"]),
        ("a.txt", []),
        ("a", []),
        (".eminor-x1y2.tmp", []),
        ("work/.eminor-x1y2.tmp", []),
        (".trash/x.md", []),
        ("work/.git/x.md", []),
        (".hidden.md", []),
        ("", []),
    ])
    func fileEventsBecomeNotePathsOrAreIgnored(path: String, expected: [String]) {
        let change = FolderChange(events: [FolderEvent(path: path, kind: .file)])
        #expect(paths(change) == expected)
    }

    @Test
    func nfdSpellingIsKeptAsReported() {
        let nfd = "cafe\u{301}.md"
        let change = FolderChange(events: [FolderEvent(path: nfd, kind: .file)])
        guard case .notes(let set) = change, let path = set.first else {
            Issue.record("expected a note path")
            return
        }
        expectSameBytes(path.description, nfd)
        #expect(set.count == 1)
    }

    @Test(arguments: [
        ("work", FolderChange.everything),
        ("a/b", .everything),
        ("", .everything),
        (".trash", .notes([])),
        (".git/objects", .notes([])),
        ("work/.cache", .notes([])),
    ])
    func directoryEventsScanUnlessUnderDotFolder(path: String, expected: FolderChange) {
        #expect(FolderChange(events: [FolderEvent(path: path, kind: .directory)]) == expected)
    }

    @Test
    func rescanRequiredBecomesEverything() {
        let events = [FolderEvent(path: "a.md", kind: .file), FolderEvent(path: "", kind: .rescanRequired)]
        #expect(FolderChange(events: events) == .everything)
    }

    @Test
    func emptyBatchIsEmptyNotes() {
        #expect(FolderChange(events: []) == .notes([]))
    }

    @Test(arguments: [(100, false), (101, true)])
    func largeBatchesBecomeEverything(count: Int, isEverything: Bool) {
        let events = (0..<count).map { FolderEvent(path: "n\($0).md", kind: .file) }
        let change = FolderChange(events: events)
        #expect((change == .everything) == isEverything)
    }

    @Test
    func duplicateEventsCountOnce() {
        let events = (0..<150).map { _ in FolderEvent(path: "a.md", kind: .file) }
        #expect(paths(FolderChange(events: events)) == ["a.md"])
    }

    @Test
    func mergingUnitesPaths() throws {
        let lhs = FolderChange.notes([try NotePath("a.md"), try NotePath("b.md")])
        let rhs = FolderChange.notes([try NotePath("b.md"), try NotePath("c.md")])
        #expect(paths(lhs.merging(rhs)) == ["a.md", "b.md", "c.md"])
    }

    @Test
    func everythingAbsorbsPaths() throws {
        let notes = FolderChange.notes([try NotePath("a.md")])
        #expect(notes.merging(.everything) == .everything)
        #expect(FolderChange.everything.merging(notes) == .everything)
        #expect(FolderChange.everything.merging(.everything) == .everything)
    }

    @Test
    func mergingAcrossTheThresholdBecomesEverything() throws {
        let first = FolderChange.notes(Set(try (0..<60).map { try NotePath("a\($0).md") }))
        let second = FolderChange.notes(Set(try (0..<60).map { try NotePath("b\($0).md") }))
        #expect(first.merging(second) == .everything)
        #expect(first.merging(first) == first)
    }
}
