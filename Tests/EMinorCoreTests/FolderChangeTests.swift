import EMinorTestSupport
import Testing

@testable import EMinorCore

struct FolderChangeTests {
    private func metadataPaths(_ change: FolderChange) -> [String]? {
        guard case .notes(_, let set) = change else {
            return nil
        }
        return set.map(\.description).sorted()
    }

    private func paths(_ change: FolderChange) -> [String]? {
        guard case .notes(let set, _) = change else {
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
        guard case .notes(let set, _) = change, let path = set.first else {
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

    @Test(arguments: [
        ("a.md", ["a.md"]),
        ("work/a.md", ["work/a.md"]),
        ("a.txt", []),
        (".trash/x.md", []),
        (".eminor-x1y2.tmp", []),
    ])
    func metadataEventsBecomeMetadataOnlyPaths(path: String, expected: [String]) {
        let change = FolderChange(events: [FolderEvent(path: path, kind: .metadata)])
        #expect(metadataPaths(change) == expected)
        #expect(paths(change) == [])
    }

    @Test
    func metadataEventsOfDirectoriesAreNotNotes() {
        let change = FolderChange(events: [FolderEvent(path: "work", kind: .metadata)])
        #expect(change == .notes([]))
    }

    @Test
    func aContentEventRemovesTheMetadataOnlyPath() {
        let events = [
            FolderEvent(path: "a.md", kind: .metadata),
            FolderEvent(path: "b.md", kind: .metadata),
            FolderEvent(path: "a.md", kind: .file),
        ]
        let change = FolderChange(events: events)
        #expect(paths(change) == ["a.md"])
        #expect(metadataPaths(change) == ["b.md"])
    }

    @Test
    func mergingUnitesMetadataOnlyPathsAndRemovesOverlap() throws {
        let lhs = FolderChange.notes(
            [try NotePath("a.md")],
            metadataOnly: [try NotePath("b.md"), try NotePath("c.md")]
        )
        let rhs = FolderChange.notes([try NotePath("b.md")], metadataOnly: [try NotePath("d.md")])
        let merged = lhs.merging(rhs)
        #expect(paths(merged) == ["a.md", "b.md"])
        #expect(metadataPaths(merged) == ["c.md", "d.md"])
    }

    @Test
    func theBoundCountsOnlyPathsToRead() throws {
        let fewRead = Set(try (0..<60).map { try NotePath("r\($0).md") })
        let fewMetadata = Set(try (0..<40).map { try NotePath("m\($0).md") })
        let change = FolderChange.notes(fewRead, metadataOnly: fewMetadata)
        #expect(change.merging(change) == change)
        #expect(metadataPaths(change)?.count == 40)
    }

    @Test
    func tooManyMetadataOnlyPathsBecomeEverything() throws {
        let many = try (0..<(FolderChange.maximumPathCount + 1)).map { try NotePath("m\($0).md") }
        let events = many.map { FolderEvent(path: $0.description, kind: .metadata) }
        #expect(FolderChange(events: events) == .everything)
    }

    @Test
    func readAndMetadataOnlyPathsTogetherAreBounded() throws {
        let read = Set(try (0..<60).map { try NotePath("r\($0).md") })
        let metadata = Set(try (0..<60).map { try NotePath("m\($0).md") })
        #expect(FolderChange.notes(read).merging(.notes([], metadataOnly: metadata)) == .everything)
    }
}
