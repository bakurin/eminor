import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreDoctorTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let otherIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a78"
    private static let thirdIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a79"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)

    @Test func aFolderOfWellFormedNotesIsClean() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("inbox.md", Self.note(id: Self.idText), in: root)
            try writeNoteFile("work/acme.md", Self.note(id: Self.otherIDText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report == DoctorReport(summaries: [], temporaryFiles: []))
            #expect(report.isClean)
        }
    }

    @Test func anEmptyFolderIsClean() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await store.diagnose().isClean)
        }
    }

    // A temporary file left by an interrupted case-only rename holds a note's text
    @Test func aLeftoverTemporaryFileAloneMakesTheFolderUnclean() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("inbox.md", Self.note(id: Self.idText), in: root)
            try writeNoteFile("work/.eminor-x.tmp", "text", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.temporaryFiles == [root.appending(path: "work/.eminor-x.tmp", directoryHint: .notDirectory)])
            #expect(!report.isClean)
            #expect(report.unreadableNotes.isEmpty)
            #expect(report.missingIDs.isEmpty)
        }
    }

    @Test func reportsEveryCategory() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("binary.md", Data([0xFF, 0xFE, 0x0A]), in: root)
            try writeNoteFile("empty.md", Data(), in: root)
            try writeNoteFile("broken.md", "---\nid: nope\n---\nbody\n", in: root)
            try writeNoteFile("conflict.md", Self.note(id: Self.otherIDText, extra: "conflict-of: acme\n"), in: root)
            try writeNoteFile("acme.md", Self.note(id: Self.idText), in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.note(id: Self.idText), in: root, modified: Self.late)
            try writeNoteFile("plain.md", "Just text\n", in: root)
            try writeNoteFile(".eminor-x.tmp", "text", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.unreadableNotes == (try paths("binary.md")))
            #expect(report.emptyNotes == (try paths("empty.md")))
            #expect(report.invalidFrontmatter == (try paths("broken.md")))
            #expect(report.conflictNotes == (try paths("conflict.md")))
            #expect(
                report.duplicateIDs == [
                    DuplicateID(
                        id: try #require(NoteID(Self.idText)),
                        owner: try NotePath("acme.md"),
                        duplicates: try paths("acme copy.md")
                    )
                ]
            )
            #expect(report.missingIDs == (try paths("plain.md")))
            #expect(report.temporaryFiles == [root.appending(component: ".eminor-x.tmp", directoryHint: .notDirectory)])
            #expect(!report.isClean)
        }
    }

    @Test(
        arguments: [
            // An interrupted create leaves an empty file, which has no id but is not a note to give one
            ("empty.md", Data(), \DoctorReport.emptyNotes),
            ("broken.md", Data("---\nconflict-of: acme\nid: nope\n---\nbody\n".utf8), \DoctorReport.invalidFrontmatter),
            ("conflict.md", Data("---\nconflict-of: acme\n---\nbody\n".utf8), \DoctorReport.conflictNotes),
            ("binary.md", Data([0x2D, 0x2D, 0x2D, 0x0A, 0xFF, 0x0A]), \DoctorReport.unreadableNotes),
        ] as [(String, Data, KeyPath<DoctorReport, [NotePath]> & Sendable)]
    )
    func aNoteFittingSeveralCategoriesIsListedOnlyInTheFirst(
        filename: String,
        data: Data,
        list: KeyPath<DoctorReport, [NotePath]> & Sendable
    ) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(filename, data, in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report[keyPath: list] == (try paths(filename)))
            #expect(listedCount(report) == 1)
        }
    }

    @Test func aConflictNoteCarryingAnOwnedIDIsNotADuplicate() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.note(id: Self.idText), in: root, modified: Self.early)
            try writeNoteFile(
                "acme conflict.md",
                Self.note(id: Self.idText, extra: "conflict-of: acme\n"),
                in: root,
                modified: Self.late
            )
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.conflictNotes == (try paths("acme conflict.md")))
            #expect(report.duplicateIDs.isEmpty)
            #expect(listedCount(report) == 1)
        }
    }

    @Test func aDuplicateGroupListsTheOwnerAndEveryDuplicateSorted() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.note(id: Self.idText), in: root, modified: Self.early)
            try writeNoteFile("zeta.md", Self.note(id: Self.idText), in: root, modified: Self.late)
            try writeNoteFile("archive/acme.md", Self.note(id: Self.idText), in: root, modified: Self.late)
            try writeNoteFile("beta.md", Self.note(id: Self.otherIDText), in: root, modified: Self.early)
            try writeNoteFile("alpha.md", Self.note(id: Self.otherIDText), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(
                report.duplicateIDs == [
                    DuplicateID(
                        id: try #require(NoteID(Self.otherIDText)),
                        owner: try NotePath("beta.md"),
                        duplicates: try paths("alpha.md")
                    ),
                    DuplicateID(
                        id: try #require(NoteID(Self.idText)),
                        owner: try NotePath("work/acme.md"),
                        duplicates: try paths("archive/acme.md", "zeta.md")
                    ),
                ]
            )
        }
    }

    @Test func listsAreSortedByPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/b.md", "text\n", in: root)
            try writeNoteFile("a.md", "text\n", in: root)
            try writeNoteFile("work/a.md", "text\n", in: root)
            try writeNoteFile("work/.eminor-b.tmp", "text", in: root)
            try writeNoteFile(".eminor-a.tmp", "text", in: root)
            try writeNoteFile("work/.eminor-a.tmp", "text", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.missingIDs == (try paths("a.md", "work/a.md", "work/b.md")))
            #expect(
                report.temporaryFiles
                    == [".eminor-a.tmp", "work/.eminor-a.tmp", "work/.eminor-b.tmp"].map {
                        root.appending(path: $0, directoryHint: .notDirectory)
                    }
            )
        }
    }

    @Test(
        arguments: [
            (Data([0xFF, 0x0A]), \DoctorReport.unreadableNotes),
            (Data(), \DoctorReport.emptyNotes),
            (Data("---\nid: nope\n---\nbody\n".utf8), \DoctorReport.invalidFrontmatter),
            (Data("---\nconflict-of: acme\n---\nbody\n".utf8), \DoctorReport.conflictNotes),
        ] as [(Data, KeyPath<DoctorReport, [NotePath]> & Sendable)]
    )
    func everyNoteListIsSortedByPath(data: Data, list: KeyPath<DoctorReport, [NotePath]> & Sendable) async throws {
        try await withTemporaryRoot { root in
            for path in ["work/b.md", "work/a.md", "b.md", "a.md"] {
                try writeNoteFile(path, data, in: root)
            }
            let store = makeStore(root: root)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report[keyPath: list] == (try paths("a.md", "b.md", "work/a.md", "work/b.md")))
        }
    }

    @Test func reportsTheIndexAsLastScannedAndTemporaryFilesAsOnDisk() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("plain.md", "text\n", in: root)
            try writeNoteFile(".eminor-x.tmp", "text", in: root)

            let report = try await store.diagnose()

            #expect(report.missingIDs.isEmpty)
            #expect(report.temporaryFiles == [root.appending(component: ".eminor-x.tmp", directoryHint: .notDirectory)])
        }
    }

    // Unreadable on its first listing, a note has no id, so the owner is made unreadable after the scan. The
    // superuser can read any file
    @Test(.enabled(if: getuid() != 0))
    func anUnreadableOwnerIsListedAsUnreadableAndStillNamedAsTheOwner() async throws {
        try await withTemporaryRoot { root in
            let owner = try writeNoteFile("acme.md", Self.note(id: Self.idText), in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.note(id: Self.idText), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: owner)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o644, of: owner)
            }
            try await store.refresh(try NotePath("acme.md"))

            let report = try await store.diagnose()

            #expect(report.unreadableNotes == (try paths("acme.md")))
            #expect(
                report.duplicateIDs == [
                    DuplicateID(
                        id: try #require(NoteID(Self.idText)),
                        owner: try NotePath("acme.md"),
                        duplicates: try paths("acme copy.md")
                    )
                ]
            )
        }
    }

    @Test func aCancelledTaskStopsTheDiagnosis() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", "text\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await store.diagnose()
            }

            await #expect(throws: CancellationError.self) {
                try await task.value
            }
        }
    }

    // MARK: Helpers

    private static func note(id: String, extra: String = "") -> String {
        "---\nid: \(id)\n\(extra)---\n# Note\n\nbody\n"
    }

    private func listedCount(_ report: DoctorReport) -> Int {
        report.unreadableNotes.count + report.emptyNotes.count + report.invalidFrontmatter.count
            + report.conflictNotes.count + report.duplicateIDs.map { $0.duplicates.count }.reduce(0, +)
            + report.missingIDs.count
    }

    @Test func aNotDownloadedNoteIsListedOnlyUnderNotDownloadedNotes() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("cloud.md", Self.note(id: Self.idText), in: root)
            try writeNoteFile("local.md", Self.note(id: Self.otherIDText), in: root)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            availability.setLocal(false, at: file)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.notDownloadedNotes == (try paths("cloud.md")))
            #expect(report.missingIDs.isEmpty)
            #expect(report.unreadableNotes.isEmpty)
            #expect(report.duplicateIDs.isEmpty)
            #expect(listedCount(report) == 0)
            #expect(!report.isClean)
        }
    }

    @Test func aNotDownloadedNoteWithoutAKnownIDIsNotReportedAsMissingOne() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("cloud.md", Self.note(id: Self.idText), in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.notDownloadedNotes == (try paths("cloud.md")))
            #expect(report.missingIDs.isEmpty)
        }
    }

    @Test func notDownloadedNotesAreListedAlongsideOtherFindingsWithoutBeingRead() async throws {
        try await withTemporaryRoot { root in
            let first = try writeNoteFile("a cloud.md", Self.note(id: Self.idText), in: root)
            let second = try writeNoteFile("b cloud.md", Self.note(id: Self.otherIDText), in: root)
            try writeNoteFile("binary.md", Data([0xFF, 0xFE, 0x0A]), in: root)
            try writeNoteFile("empty.md", "", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: first)
            availability.setLocal(false, at: second)
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()

            let report = try await store.diagnose()

            #expect(report.notDownloadedNotes == (try paths("a cloud.md", "b cloud.md")))
            #expect(report.unreadableNotes == (try paths("binary.md")))
            #expect(report.emptyNotes == (try paths("empty.md")))
            #expect(report.missingIDs.isEmpty)
        }
    }
}
