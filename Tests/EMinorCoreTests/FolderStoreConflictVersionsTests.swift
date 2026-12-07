import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

// Fails the first coordinated write of a conflict note, as a full disk or a permission error would
private final class ConflictWriteFailingFileAccess: FileAccessCoordinating {
    private let remainingFailures: Mutex<Int>

    init(failures: Int) {
        remainingFailures = Mutex(failures)
    }

    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        try body(url)
    }

    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        let shouldFail = remainingFailures.withLock { remaining in
            guard url.lastPathComponent.contains("(conflict"), remaining > 0 else {
                return false
            }
            remaining -= 1
            return true
        }
        if shouldFail {
            throw .io(url, reason: "write file")
        }
        return try body(url)
    }

    func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        try body(source, target)
    }
}

// Hands over one version, then reports the file as gone, as when the file is deleted while versions are listed
private struct VanishingConflictVersions: ConflictVersionSource {
    let version: String

    func hasUnresolvedConflicts(at url: URL) -> Bool {
        true
    }

    func resolveConflictVersions(
        of path: NotePath,
        at url: URL,
        keeping: (ConflictVersion) -> ConflictVersionDecision
    ) throws(StoreError) -> ConflictVersionReport {
        _ = keeping(ConflictVersion(contents: Data(version.utf8), modificationDate: nil))
        throw .notFound(path)
    }
}

struct FolderStoreConflictVersionsTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let createdText = "2024-06-04T12:00:00Z"
    private static let created = Date(timeIntervalSince1970: 1_717_502_400)
    // 2025-06-15T15:06:40Z, 16:06 in the store's time zone
    private static let versionDate = Date(timeIntervalSince1970: 1_750_000_000)
    private static let otherVersionDate = Date(timeIntervalSince1970: 1_750_003_600)
    private static let versionName = "acme (conflict 2025-06-15 16-06).md"
    private static let otherVersionName = "acme (conflict 2025-06-15 17-06).md"
    private static let nowName = "acme (conflict 2026-11-22 15-20).md"
    private static let currentText = "---\nid: \(idText)\ncreated: \(createdText)\n---\n# Acme\n\ncurrent\n"
    private static let versionText =
        "---\nid: \(idText)\ncreated: \(createdText)\n---\n# Acme\n\nfrom the other device\n"

    private struct Fixture {
        let root: URL
        let file: URL
        let source: FakeConflictVersions
        let store: FolderStore
        let path: NotePath
    }

    private static func withFixture(
        fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
        _ body: (Fixture) async throws -> Void
    ) async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", currentText, in: root)
            let source = FakeConflictVersions()
            let store = makeStore(root: root, fileAccess: fileAccess, conflictVersions: source)
            try await store.scan()
            try await body(Fixture(root: root, file: file, source: source, store: store, path: try NotePath("acme.md")))
        }
    }

    @Test func aVersionBecomesAConflictNoteLabelledWithItsDate() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.setVersions(
                [.init(Self.versionText, modificationDate: Self.versionDate)],
                at: fixture.file
            )

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            let conflictPath = try NotePath(Self.versionName)
            #expect(result.written == [fixture.path: [conflictPath]])
            #expect(result.failures.isEmpty)
            #expect(result.pending.isEmpty)
            let copy = NoteDocument(text: try readNoteFile(Self.versionName, in: fixture.root))
            let copyID = try #require(copy.metadata.id)
            #expect(copyID != NoteID(Self.idText))
            #expect(copy.metadata.created == Self.created)
            #expect(copy.isConflictNote)
            expectSameBytes(
                copy.serialized(),
                "---\nid: \(copyID)\ncreated: \(Self.createdText)\nconflict-of: \(Self.idText)\n---\n"
                    + "# Acme\n\nfrom the other device\n"
            )
            expectSameBytes(try readNoteFile("acme.md", in: fixture.root), Self.currentText)
            #expect(fixture.source.unresolvedVersions(at: fixture.file).isEmpty)
            #expect(await fixture.store.summary(at: conflictPath)?.isConflictNote == true)
            #expect(await fixture.store.path(for: copyID) == conflictPath)
        }
    }

    @Test func aVersionWithoutADateIsLabelledWithTheCurrentTime() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.setVersions([.init(Self.versionText)], at: fixture.file)

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result.written == [fixture.path: [try NotePath(Self.nowName)]])
        }
    }

    @Test func aVersionEqualToTheCurrentFileIsResolvedWithoutANote() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.setVersions([.init(Self.currentText, modificationDate: Self.versionDate)], at: fixture.file)

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result == ConflictVersionsResult())
            #expect(fixture.source.unresolvedVersions(at: fixture.file).isEmpty)
            #expect(try entries(in: fixture.root) == ["acme.md"])
        }
    }

    @Test func identicalVersionsGiveOneNote() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.setVersions(
                [
                    .init(Self.versionText, modificationDate: Self.versionDate),
                    .init(Self.versionText, modificationDate: Self.otherVersionDate),
                ],
                at: fixture.file
            )

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result.written == [fixture.path: [try NotePath(Self.versionName)]])
            #expect(try entries(in: fixture.root) == ["acme (conflict 2025-06-15 16-06).md", "acme.md"])
            #expect(fixture.source.unresolvedVersions(at: fixture.file).isEmpty)
        }
    }

    @Test func aResolutionThatDoesNothingGivesOneNoteAcrossCalls() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.resolvesSilently = true
            fixture.source.setVersions([.init(Self.versionText, modificationDate: Self.versionDate)], at: fixture.file)

            let first = await fixture.store.keepConflictVersions(of: [fixture.path])
            let second = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(first.written.count == 1)
            #expect(second == ConflictVersionsResult())
            #expect(fixture.source.resolutions.count == 2)
            #expect(try entries(in: fixture.root).count == 2)
        }
    }

    @Test func versionsWithTheSameDateAndSizeButOtherBytesAreBothKept() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.resolvesSilently = true
            let first = Self.versionText
            let second = first.replacingOccurrences(of: "other", with: "OTHER")
            #expect(first.utf8.count == second.utf8.count)

            fixture.source.setVersions([.init(first, modificationDate: Self.versionDate)], at: fixture.file)
            _ = await fixture.store.keepConflictVersions(of: [fixture.path])
            fixture.source.setVersions([.init(second, modificationDate: Self.versionDate)], at: fixture.file)
            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result.written[fixture.path]?.count == 1)
            #expect(try entries(in: fixture.root).count == 3)
        }
    }

    @Test func aFileGoneAfterANoteWasWrittenStillReportsTheNote() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.currentText, in: root)
            let source = VanishingConflictVersions(version: Self.versionText)
            let store = makeStore(root: root, conflictVersions: source)
            try await store.scan()
            let path = try NotePath("acme.md")

            let result = await store.keepConflictVersions(of: [path])

            #expect(result.written[path]?.count == 1)
        }
    }

    @Test(arguments: [
        Data([0x23, 0x20, 0xFF, 0xFE, 0x0A]),
        Data("---\nid: [broken\n---\n# Acme\n\nfrom the other device\n".utf8),
    ])
    func aVersionThatCannotBeEditedIsCopiedByteForByte(bytes: Data) async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.setVersions(
                [.init(bytes: bytes, modificationDate: Self.versionDate)],
                at: fixture.file
            )

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result.written == [fixture.path: [try NotePath(Self.versionName)]])
            let copy = try Data(contentsOf: fixture.root.appending(component: Self.versionName))
            #expect(copy == bytes)
        }
    }

    @Test func aVersionNotYetLocalIsReportedAndLeft() async throws {
        try await Self.withFixture { (fixture) async throws in
            fixture.source.setVersions(
                [
                    .init(Self.versionText, modificationDate: Self.versionDate, hasLocalContents: false),
                    .init("---\nid: \(Self.idText)\n---\nlocal\n", modificationDate: Self.otherVersionDate),
                ],
                at: fixture.file
            )

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result.written == [fixture.path: [try NotePath(Self.otherVersionName)]])
            #expect(result.pending == [fixture.path])
            #expect(result.failures.isEmpty)
            #expect(fixture.source.unresolvedVersions(at: fixture.file).count == 1)
            #expect(!noteFileExists(Self.versionName, in: fixture.root))
        }
    }

    @Test func aWriteFailureLeavesThatVersionAndContinuesWithTheNext() async throws {
        try await Self.withFixture(fileAccess: ConflictWriteFailingFileAccess(failures: 1)) { (fixture) async throws in
            fixture.source.setVersions(
                [
                    .init(Self.versionText, modificationDate: Self.versionDate),
                    .init("---\nid: \(Self.idText)\n---\nsecond\n", modificationDate: Self.otherVersionDate),
                ],
                at: fixture.file
            )

            let result = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(result.written == [fixture.path: [try NotePath(Self.otherVersionName)]])
            #expect(
                result.failures[fixture.path]
                    == .io(fixture.root.appending(component: Self.versionName), reason: "write file")
            )
            #expect(result.pending == [fixture.path])
            let left = fixture.source.unresolvedVersions(at: fixture.file)
            #expect(left.map(\.contents) == [Data(Self.versionText.utf8)])

            let retry = await fixture.store.keepConflictVersions(of: [fixture.path])

            #expect(retry.written == [fixture.path: [try NotePath(Self.versionName)]])
            #expect(retry.pending.isEmpty)
            #expect(fixture.source.unresolvedVersions(at: fixture.file).isEmpty)
        }
    }

    @Test func aGoneFileAndAPathThatIsNotANoteAreSkipped() async throws {
        try await Self.withFixture { (fixture) async throws in
            try createFolder("folder.md", in: fixture.root)
            let folder = fixture.root.appending(component: "folder.md")
            fixture.source.setVersions([.init(Self.versionText)], at: folder)
            let gone = try NotePath("gone.md")

            let result = await fixture.store.keepConflictVersions(of: [gone, try NotePath("folder.md")])

            #expect(result == ConflictVersionsResult())
            #expect(fixture.source.resolutions.isEmpty)
        }
    }

    @Test func aCancelledCallReportsTheUnreachedPathsAsPending() async throws {
        try await Self.withFixture { (fixture) async throws in
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await fixture.store.keepConflictVersions(of: [fixture.path])
            }

            let result = await task.value

            #expect(result.pending == [fixture.path])
            #expect(fixture.source.resolutions.isEmpty)
        }
    }

    @Test func theLookupReturnsOnlyFlaggedPathsAndReadsNothing() async throws {
        try await withTemporaryRoot { root in
            let flagged = try writeNoteFile("acme.md", Self.currentText, in: root)
            try writeNoteFile("beta.md", "Beta\n", in: root)
            let source = FakeConflictVersions()
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess, conflictVersions: source)
            source.setVersions([.init(Self.versionText)], at: flagged)

            let result = await store.pathsWithUnresolvedConflicts(among: try paths("acme.md", "beta.md", "gone.md"))

            #expect(result == (try paths("acme.md")))
            #expect(fileAccess.accesses.isEmpty)
            #expect(source.lookups.count == 3)
        }
    }

    @Test func aVersionOfANotDownloadedNoteStaysPendingUntilTheNoteIsLocal() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.currentText, in: root)
            let source = FakeConflictVersions()
            let availability = FakeContentAvailability()
            let access = RecordingFileAccess()
            let store = makeStore(
                root: root,
                fileAccess: access,
                conflictVersions: source,
                contentAvailability: availability
            )
            try await store.scan()
            let path = try NotePath("acme.md")
            source.setVersions([.init(Self.versionText, modificationDate: Self.versionDate)], at: file)
            availability.setLocal(false, at: file)
            let readsBefore = access.accesses.count

            let result = await store.keepConflictVersions(of: [path])

            #expect(result.pending == [path])
            #expect(result.written.isEmpty)
            #expect(result.failures.isEmpty)
            #expect(source.resolutions.isEmpty)
            #expect(source.unresolvedVersions(at: file).count == 1)
            #expect(access.accesses.count == readsBefore)

            availability.setLocal(true, at: file)
            let retry = await store.keepConflictVersions(of: [path])

            #expect(retry.written == [path: [try NotePath(Self.versionName)]])
            #expect(retry.pending.isEmpty)
            #expect(source.unresolvedVersions(at: file).isEmpty)
            #expect(try entries(in: root) == ["acme (conflict 2025-06-15 16-06).md", "acme.md"])
        }
    }
}
