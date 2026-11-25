import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

// Fixtures are created through POSIX calls because Foundation on Apple platforms stores new names decomposed (NFD),
// which would hide every NFC case
struct FileOperationsTests {
    // MARK: Reading

    @Test func readReturnsTheBytesThroughOneCoordinatedRead() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            try createFile("acme.md", "hello", in: root)
            let note = root.appending(component: "acme.md")

            #expect(try operations.read(NotePath("acme.md")) == Data("hello".utf8))
            #expect(fileAccess.accesses == [.reading(note.path)])
        }
    }

    @Test func readOfAMissingFileReturnsNil() async throws {
        try await withTemporaryRoot { root throws in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            #expect(try operations.read(NotePath("missing.md")) == nil)
        }
    }

    // MARK: Atomic replace

    @Test func replaceWritesTheNewContentAndLeavesNothingElse() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFile("acme.md", "old", in: root)
            let note = root.appending(component: "acme.md")

            try operations.replace(NotePath("acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            #expect(try Data(contentsOf: note) == Data("new".utf8))
            #expect(try entries(in: root) == ["acme.md"])
        }
    }

    @Test func replaceRemovesTheReplacementDirectory() async throws {
        try await withTemporaryRoot { root in
            let recorder = URLRecorder()
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                replacementDirectory: { target in
                    let directory = try FileOperations.systemReplacementDirectory(for: target)
                    recorder.record(directory)
                    return directory
                }
            )
            try createFile("acme.md", "old", in: root)
            let note = root.appending(component: "acme.md")

            try operations.replace(NotePath("acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            let directory = try #require(recorder.urls.first)
            #expect(!isInside(directory, root))
            #expect(!FileManager.default.fileExists(atPath: directory.path))
            #expect(try Data(contentsOf: note) == Data("new".utf8))
        }
    }

    @Test func temporaryNamesAreHiddenAndNeverNotes() throws {
        let names = (0..<20).map { _ in FileOperations.makeTemporaryName() }
        for name in names {
            #expect(name.hasPrefix(".eminor-"))
            #expect(name.hasSuffix(".tmp"))
            #expect(FileOperations.isTemporaryName(name))
            #expect(throws: StoreError.self) {
                try NotePath(name)
            }
        }
        #expect(Set(names).count == names.count)
    }

    @Test(arguments: [
        (".eminor-x.tmp", true), (".eminor-.tmp", true), (".eminor-x.md", false), ("eminor-x.tmp", false),
        (".Eminor-x.tmp", false), (".eminor-x.TMP", false), (".eminor-tmp", false), (".eminor-x.tmp.md", false),
    ])
    func recognisesTemporaryNamesByteExactly(name: String, isTemporary: Bool) {
        #expect(FileOperations.isTemporaryName(name) == isTemporary)
    }

    @Test func replaceFallsBackToTheTargetFolderWhenTheReplacementDirectoryIsInsideTheRoot() async throws {
        try await withTemporaryRoot { root in
            let inside = root.appending(component: "inside")
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                // Never created, so the replace succeeds only if the temporary file goes elsewhere, whatever the
                // user's privileges
                replacementDirectory: { _ in inside }
            )
            try createFolder("work", in: root)
            try createFile("work/acme.md", "old", in: root)
            let folder = root.appending(component: "work")
            let note = folder.appending(component: "acme.md")

            try operations.replace(NotePath("work/acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            #expect(try Data(contentsOf: note) == Data("new".utf8))
            #expect(try entries(in: folder) == ["acme.md"])
            #expect(try entries(in: root) == ["work"])
        }
    }

    // The fallback puts the temporary file next to the target, where a leftover would stay inside the root. Forcing
    // the failure relies on BSD file flags
    #if canImport(Darwin)
        @Test func aFailedReplaceRemovesTheTemporaryFileNextToTheTarget() async throws {
            try await withTemporaryRoot { root in
                let operations = FileOperations(
                    root: root,
                    fileAccess: PassThroughFileAccess(),
                    replacementDirectory: { _ in root }
                )
                try createFolder("work", in: root)
                try createFile("work/acme.md", "old", in: root)
                let folder = root.appending(component: "work")
                let note = folder.appending(component: "acme.md")
                // An immutable file cannot be renamed over, so the replace fails after the temporary file is written
                try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: note.path)
                defer {
                    // Without this the temporary root cannot be removed; a leftover there affects no other test
                    try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: note.path)
                }

                #expect(throws: StoreError.io(note, reason: "replace file")) {
                    try operations.replace(
                        NotePath("work/acme.md"),
                        ifContentsEqual: Data("old".utf8),
                        with: Data("new".utf8)
                    )
                }

                #expect(try entries(in: folder) == ["acme.md"])
                #expect(try Data(contentsOf: note) == Data("old".utf8))
            }
        }
    #endif

    @Test func replaceKeepsTheTargetFolderWhenItIsTheReplacementDirectory() async throws {
        try await withTemporaryRoot { root in
            let folder = root.appending(component: "work")
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                replacementDirectory: { _ in folder }
            )
            try createFolder("work", in: root)
            try createFile("work/acme.md", "old", in: root)
            let note = folder.appending(component: "acme.md")

            try operations.replace(NotePath("work/acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            #expect(try Data(contentsOf: note) == Data("new".utf8))
            #expect(try entries(in: folder) == ["acme.md"])
        }
    }

    // Another process may still be using a replacement directory it shares with this one
    @Test func replaceKeepsAReplacementDirectoryOutsideTheRootThatIsNotEmpty() async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try createFile("other.tmp", "another writer", in: outside)
                let operations = FileOperations(
                    root: root,
                    fileAccess: PassThroughFileAccess(),
                    replacementDirectory: { _ in outside }
                )
                try createFile("acme.md", "old", in: root)
                let note = root.appending(component: "acme.md")

                try operations.replace(NotePath("acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

                #expect(try Data(contentsOf: note) == Data("new".utf8))
                #expect(try entries(in: outside) == ["other.tmp"])
            }
        }
    }

    @Test func replaceKeepsAReplacementDirectoryThatIsAnAncestorOfTheRoot() async throws {
        try await withTemporaryRoot { outer in
            let root = outer.appending(component: "notes")
            try createFolder("notes", in: outer)
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                replacementDirectory: { _ in outer }
            )
            try createFile("acme.md", "old", in: root)
            let note = root.appending(component: "acme.md")

            try operations.replace(NotePath("acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            #expect(try Data(contentsOf: note) == Data("new".utf8))
            #expect(try entries(in: outer) == ["notes"])
            #expect(try entries(in: root) == ["acme.md"])
        }
    }

    @Test func replaceKeepsAFolderOfNotesInsideTheRootGivenAsTheReplacementDirectory() async throws {
        try await withTemporaryRoot { root in
            let archive = root.appending(component: "archive")
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                replacementDirectory: { _ in archive }
            )
            try createFolder("archive", in: root)
            try createFile("archive/old.md", "kept", in: root)
            try createFolder("work", in: root)
            try createFile("work/acme.md", "old", in: root)
            let note = root.appending(path: "work/acme.md")

            try operations.replace(NotePath("work/acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            #expect(try Data(contentsOf: note) == Data("new".utf8))
            #expect(try entries(in: archive) == ["old.md"])
            #expect(try entries(in: root.appending(component: "work")) == ["acme.md"])
        }
    }

    @Test func replaceComparesAndWritesInsideOneCoordinatedWrite() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            try createFile("acme.md", "old", in: root)
            let note = root.appending(component: "acme.md")

            try operations.replace(NotePath("acme.md"), ifContentsEqual: Data("old".utf8), with: Data("new".utf8))

            #expect(try Data(contentsOf: note) == Data("new".utf8))
            #expect(fileAccess.accesses == [.writing(note.path)])
        }
    }

    @Test func replaceOfAChangedFileIsAConflictAndWritesNothing() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFile("acme.md", "changed", in: root)
            let path = try NotePath("acme.md")

            #expect(throws: StoreError.conflict(path)) {
                try operations.replace(path, ifContentsEqual: Data("old".utf8), with: Data("new".utf8))
            }

            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data("changed".utf8))
        }
    }

    @Test func replaceOfAMissingFileIsNotFoundAndCreatesNothing() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            let path = try NotePath("acme.md")

            #expect(throws: StoreError.notFound(path)) {
                try operations.replace(path, ifContentsEqual: Data("old".utf8), with: Data("new".utf8))
            }

            #expect(try entries(in: root).isEmpty)
        }
    }

    // MARK: Claiming a new name

    @Test(arguments: [
        (["acme.md"], "acme", "acme-2.md"),
        (["Acme.md"], "acme", "acme-2.md"),
        (["ACME.MD", "acme-2.md"], "acme", "acme-3.md"),
        (["cafe\u{301}.md"], "caf\u{E9}", "caf\u{E9}-2.md"),
        (["caf\u{E9}.md"], "cafe\u{301}", "cafe\u{301}-2.md"),
        (["notes.txt"], "acme", "acme.md"),
    ])
    func claimTakesTheFirstFreeCandidateInsideOneCoordinatedWrite(
        existing: [String],
        slug: String,
        expected: String
    ) async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            for name in existing {
                try createFile(name, "other", in: root)
            }

            let claimed = try operations.claim(candidates(slug), in: root, data: Data("body".utf8))

            expectSameBytes(Slug.collisionKey(claimed), Slug.collisionKey(expected))
            #expect(try entries(in: root).contains { Array($0.utf8) == Array(claimed.utf8) })
            #expect(fileAccess.accesses == [.writing(root.appending(component: expected).path)])
            #expect(try Data(contentsOf: root.appending(component: claimed)) == Data("body".utf8))
            for name in existing {
                #expect(try Data(contentsOf: root.appending(component: name)) == Data("other".utf8))
            }
        }
    }

    @Test func claimMovesOnWhenTheCandidateAppearsBeforeTheWrite() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            let first = root.appending(component: "acme.md")
            let second = root.appending(component: "acme-2.md")
            fileAccess.setHook { access in
                if access == .writing(first.path) {
                    FileManager.default.createFile(atPath: first.path, contents: Data("other".utf8))
                }
            }

            let claimed = try operations.claim(candidates("acme"), in: root, data: Data("body".utf8))

            #expect(claimed == "acme-2.md")
            #expect(fileAccess.accesses == [.writing(first.path), .writing(second.path)])
            #expect(try Data(contentsOf: first) == Data("other".utf8))
            #expect(try Data(contentsOf: second) == Data("body".utf8))
        }
    }

    @Test func textWrittenIntoThePlaceholderByAnotherWriterSurvives() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            let first = root.appending(component: "acme.md")

            let claimed = try operations.claim(
                candidates("acme"),
                in: root,
                data: Data("body".utf8),
                afterCreatingPlaceholder: { placeholder in
                    if placeholder.lastPathComponent == "acme.md" {
                        FileManager.default.createFile(atPath: placeholder.path, contents: Data("other".utf8))
                    }
                }
            )

            #expect(claimed == "acme-2.md")
            #expect(try Data(contentsOf: first) == Data("other".utf8))
            #expect(try Data(contentsOf: root.appending(component: "acme-2.md")) == Data("body".utf8))
        }
    }

    @Test func failedContentWriteRemovesTheEmptyPlaceholder() async throws {
        try await withTemporaryRoot { root throws in
            let missing = root.deletingLastPathComponent().appending(component: "eminor-missing-\(UUID().uuidString)")
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                replacementDirectory: { _ in missing }
            )

            let error = #expect(throws: StoreError.self) {
                try operations.claim(candidates("acme"), in: root, data: Data("body".utf8))
            }

            guard case .io = error else {
                Issue.record("expected an io error, got \(String(describing: error))")
                return
            }
            #expect(try entries(in: root).isEmpty)
        }
    }

    // The superuser can read any file
    @Test(.enabled(if: getuid() != 0))
    func aPlaceholderThatCannotBeReadBackIsRemoved() async throws {
        try await withTemporaryRoot { root throws in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            let placeholder = root.appending(component: "acme.md")

            #expect(throws: StoreError.io(placeholder, reason: "read file")) {
                try operations.claim(
                    candidates("acme"),
                    in: root,
                    data: Data("body".utf8),
                    afterCreatingPlaceholder: { url in
                        // A failure leaves the placeholder readable, so the claim succeeds and the expectation fails
                        try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
                    }
                )
            }

            #expect(try entries(in: root).isEmpty)
        }
    }

    @Test func aPlaceholderFilledByAnotherWriterIsKeptWhenTheWriteFails() async throws {
        try await withTemporaryRoot { root throws in
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                replacementDirectory: { target in
                    try Data("other".utf8).write(to: target)
                    throw CocoaError(.fileWriteUnknown)
                }
            )

            let error = #expect(throws: StoreError.self) {
                try operations.claim(candidates("acme"), in: root, data: Data("body".utf8))
            }

            #expect(error?.code == "io_error")
            #expect(try entries(in: root) == ["acme.md"])
            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data("other".utf8))
        }
    }

    // MARK: Canonical spelling

    @Test func exactEntriesKeepTheirSpelling() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder("work", in: root)
            try createFile("work/acme.md", "a", in: root)

            let canonical = try operations.canonicalComponents(["work", "acme.md"])

            #expect(canonical == ["work", "acme.md"])
        }
    }

    @Test(.enabled(if: isTemporaryVolumeCaseSensitive))
    func anExactEntryWinsOverACaseVariant() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder("Work", in: root)
            try createFolder("work", in: root)

            #expect(try operations.canonicalComponents(["work"]) == ["work"])
            #expect(try operations.canonicalComponents(["Work"]) == ["Work"])
        }
    }

    @Test(arguments: [
        (["Work", "Acme.md"], ["work", "acme.md"]),
        (["cafe\u{301}", "re\u{301}sume\u{301}.md"], ["caf\u{E9}", "r\u{E9}sum\u{E9}.md"]),
        (["caf\u{E9}", "Notes.md"], ["CAFE\u{301}", "notes.md"]),
    ])
    func aUniqueVariantResolvesToTheDiskSpelling(disk: [String], requested: [String]) async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder(disk[0], in: root)
            try createFile("\(disk[0])/\(disk[1])", "a", in: root)

            let canonical = try operations.canonicalComponents(requested)

            try #require(canonical.count == disk.count)
            for (actual, expected) in zip(canonical, disk) {
                expectSameBytes(actual, expected)
            }
        }
    }

    @Test(.enabled(if: isTemporaryVolumeCaseSensitive))
    func severalVariantsWithoutAnExactEntryDoNotMatch() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder("Work", in: root)
            try createFolder("WORK", in: root)

            #expect(try operations.canonicalComponents(["work", "acme.md"]) == ["work", "acme.md"])
        }
    }

    @Test func missingComponentsAreKeptAsGiven() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder("work", in: root)

            #expect(try operations.canonicalComponents(["Missing", "Acme.md"]) == ["Missing", "Acme.md"])
            #expect(try operations.canonicalComponents(["Work", "New.md"]) == ["work", "New.md"])
            #expect(try operations.canonicalComponents([]) == [])
        }
    }

    // MARK: Moving without replacing

    @Test(arguments: ["renamed.md", "archive/acme.md", "archive/Renamed.MD"])
    func moveKeepsTheBytesAndTheFileIdentity(target: String) async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            try createFolder("archive", in: root)
            try createFile("acme.md", "content\r\n", in: root)
            let source = root.appending(component: "acme.md")
            let identity = try fileIdentity(source)
            let targetPath = try NotePath(target)
            let destination = operations.url(for: targetPath)

            let moved = try operations.move(try NotePath("acme.md"), to: targetPath)

            expectSameBytes(moved, targetPath.filename)
            #expect(!FileManager.default.fileExists(atPath: source.path))
            #expect(try Data(contentsOf: destination) == Data("content\r\n".utf8))
            #expect(try fileIdentity(destination) == identity)
            #expect(fileAccess.accesses == [.moving(source.path, destination.path)])
            #expect(fileAccess.moveResults == [true])
        }
    }

    @Test func aRespellingThroughAHiddenNameReportsTheMove() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let renames = ScriptedRename(failures: [1: .fileWriteFileExists])
            let operations = FileOperations(root: root, fileAccess: fileAccess, renameItem: renames.rename)
            try createFile("acme.md", "content", in: root)

            let moved = try operations.move(try NotePath("acme.md"), to: try NotePath("Acme.md"))

            expectSameBytes(moved, "Acme.md")
            #expect(renames.callCount == 3)
            #expect(fileAccess.moveResults == [true])
        }
    }

    @Test func aFailedMoveReportsNothing() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let renames = ScriptedRename(failures: [1: .fileWriteUnknown])
            let operations = FileOperations(root: root, fileAccess: fileAccess, renameItem: renames.rename)
            try createFile("acme.md", "content", in: root)

            #expect(throws: StoreError.self) {
                try operations.move(try NotePath("acme.md"), to: try NotePath("other.md"))
            }

            #expect(fileAccess.accesses.count == 1)
            #expect(fileAccess.moveResults.isEmpty)
        }
    }

    // Another writer can take the name between choosing it and moving onto it
    @Test func aCandidateTakenDuringTheMoveReportsNoMoveAndTheNextOneDoes() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            try createFolder("trash", in: root)
            try createFile("acme.md", "note", in: root)
            let source = root.appending(component: "acme.md")
            let trash = root.appending(component: "trash")
            let racing = trash.appending(component: "acme.md")
            let used = trash.appending(component: "acme-2.md")
            fileAccess.setHook { access in
                if access == .moving(source.path, racing.path) {
                    FileManager.default.createFile(atPath: racing.path, contents: Data("racing".utf8))
                }
            }

            let moved = try operations.moveUnderFreeName(
                try NotePath("acme.md"),
                into: trash,
                candidates: candidates("acme")
            )

            expectSameBytes(moved, "acme-2.md")
            #expect(fileAccess.accesses == [.moving(source.path, racing.path), .moving(source.path, used.path)])
            #expect(fileAccess.moveResults == [false, true])
            #expect(try Data(contentsOf: racing) == Data("racing".utf8))
            #expect(try Data(contentsOf: used) == Data("note".utf8))
        }
    }

    @Test(arguments: ["other.md", "Other.md", "OTHER.MD", "caf\u{E9}.md", "CAFE\u{301}.md"])
    func moveOntoAnExistingNameIsNameTaken(target: String) async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let operations = FileOperations(root: root, fileAccess: fileAccess)
            try createFile("acme.md", "a", in: root)
            try createFile("other.md", "b", in: root)
            try createFile("cafe\u{301}.md", "c", in: root)
            let targetPath = try NotePath(target)

            #expect(throws: StoreError.nameTaken(targetPath)) {
                try operations.move(try NotePath("acme.md"), to: targetPath)
            }

            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data("a".utf8))
            #expect(try Data(contentsOf: root.appending(component: "other.md")) == Data("b".utf8))
            #expect(try Data(contentsOf: root.appending(component: "cafe\u{301}.md")) == Data("c".utf8))
            #expect(fileAccess.accesses.isEmpty)
        }
    }

    @Test(arguments: [("acme.md", "Acme.md"), ("acme.md", "ACME.MD"), ("Caf\u{E9}.md", "caf\u{E9}.md")])
    func caseOnlyRenameOfTheSameFileSucceeds(source: String, target: String) async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFile(source, "content", in: root)
            let identity = try fileIdentity(root.appending(component: source))

            let moved = try operations.move(try NotePath(source), to: try NotePath(target))

            let names = try entries(in: root)
            try #require(names.count == 1)
            expectSameBytes(names[0], moved)
            // The platform may store the name in another normalisation, but the case must be the requested one
            expectSameBytes(moved.precomposedStringWithCanonicalMapping, target.precomposedStringWithCanonicalMapping)
            let destination = root.appending(component: moved)
            #expect(try Data(contentsOf: destination) == Data("content".utf8))
            #expect(try fileIdentity(destination) == identity)
        }
    }

    // Volumes that report a case-only rename as an existing destination are not available on demand, so the first
    // rename is scripted to fail that way
    @Test func aCaseOnlyRenameReportedAsAnExistingNameGoesThroughAHiddenName() async throws {
        try await withTemporaryRoot { root in
            let renames = ScriptedRename(failures: [1: .fileWriteFileExists])
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                renameItem: renames.rename
            )
            try createFile("acme.md", "content", in: root)
            let identity = try fileIdentity(root.appending(component: "acme.md"))

            let moved = try operations.move(try NotePath("acme.md"), to: try NotePath("Acme.md"))

            #expect(renames.callCount == 3)
            expectSameBytes(moved, "Acme.md")
            #expect(try entries(in: root).map(Slug.collisionKey) == ["acme.md"])
            #expect(try entries(in: root).allSatisfy { !$0.hasPrefix(".") })
            let destination = root.appending(component: moved)
            #expect(try Data(contentsOf: destination) == Data("content".utf8))
            #expect(try fileIdentity(destination) == identity)
        }
    }

    @Test(arguments: [
        (CocoaError.Code.fileWriteUnknown, "io_error"),
        (CocoaError.Code.fileWriteFileExists, "name_taken"),
    ])
    func aFailedSecondStepOfACaseOnlyRenamePutsTheNoteBack(failure: CocoaError.Code, code: String) async throws {
        try await withTemporaryRoot { root in
            let renames = ScriptedRename(failures: [1: .fileWriteFileExists, 3: failure])
            let operations = FileOperations(
                root: root,
                fileAccess: PassThroughFileAccess(),
                renameItem: renames.rename
            )
            try createFile("acme.md", "content", in: root)
            let identity = try fileIdentity(root.appending(component: "acme.md"))

            let error = #expect(throws: StoreError.self) {
                try operations.move(try NotePath("acme.md"), to: try NotePath("Acme.md"))
            }

            #expect(error?.code == code)
            #expect(renames.callCount == 4)
            #expect(try entries(in: root) == ["acme.md"])
            let note = root.appending(component: "acme.md")
            #expect(try Data(contentsOf: note) == Data("content".utf8))
            #expect(try fileIdentity(note) == identity)
        }
    }

    @Test(.enabled(if: isTemporaryVolumeCaseSensitive))
    func moveOntoACaseVariantOfAnotherFileIsNameTaken() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFile("acme.md", "a", in: root)
            try createFile("Acme.md", "b", in: root)
            let target = try NotePath("Acme.md")

            #expect(throws: StoreError.nameTaken(target)) {
                try operations.move(try NotePath("acme.md"), to: target)
            }

            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data("a".utf8))
            #expect(try Data(contentsOf: root.appending(component: "Acme.md")) == Data("b".utf8))
        }
    }

    @Test(arguments: ["missing.md", "Acme.md"])
    func moveOfAMissingSourceIsNotFound(source: String) async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFile("acme.md", "a", in: root)
            let sourcePath = try NotePath(source)

            #expect(throws: StoreError.notFound(sourcePath)) {
                try operations.move(sourcePath, to: try NotePath("renamed.md"))
            }
            #expect(try entries(in: root) == ["acme.md"])
        }
    }

    // MARK: Symbolic links

    @Test func symlinkedFolderComponentsAreInvalidPaths() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder("real", in: root)
            try createFolder("real/sub", in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link"),
                withDestinationURL: root.appending(component: "real")
            )
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "real").appending(component: "outside"),
                withDestinationURL: root.deletingLastPathComponent()
            )

            #expect(throws: StoreError.invalidPath("link")) {
                try operations.checkFolder(["link"])
            }
            #expect(throws: StoreError.invalidPath("link/sub")) {
                try operations.checkFolder(["link", "sub"])
            }
            #expect(throws: StoreError.invalidPath("real/outside/x")) {
                try operations.checkFolder(["real", "outside", "x"])
            }
            try operations.checkFolder(["real", "sub"])
            try operations.checkFolder(["real", "missing", "deeper"])
            try operations.checkFolder([])
        }
    }

    @Test func entryTypeDoesNotFollowSymbolicLinks() async throws {
        try await withTemporaryRoot { root in
            try createFile("target.md", "a", in: root)
            try createFolder("folder.md", in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link.md"),
                withDestinationURL: root.appending(component: "target.md")
            )

            #expect(try FileOperations.entryType(root.appending(component: "target.md")) == .typeRegular)
            #expect(try FileOperations.entryType(root.appending(component: "folder.md")) == .typeDirectory)
            #expect(try FileOperations.entryType(root.appending(component: "link.md")) == .typeSymbolicLink)
            #expect(try FileOperations.entryType(root.appending(component: "missing.md")) == nil)
        }
    }

    // MARK: Folders

    @Test func createFolderMakesMissingParentsAndAcceptsAnExistingFolder() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFolder("work", in: root)

            try operations.createFolder(["work", "clients", "2026"])
            try operations.createFolder(["work", "clients", "2026"])

            #expect(try FileOperations.entryType(root.appending(path: "work/clients/2026")) == .typeDirectory)
            #expect(try entries(in: root) == ["work"])
        }
    }

    @Test func createFolderFailsWhenAFileIsInTheWay() async throws {
        try await withTemporaryRoot { root in
            let operations = FileOperations(root: root, fileAccess: PassThroughFileAccess())
            try createFile("work", "text", in: root)

            #expect(throws: StoreError.io(root.appending(component: "work"), reason: "create folder")) {
                try operations.createFolder(["work"])
            }
        }
    }

    // MARK: Helpers

    private func candidates(_ slug: String) -> some Sequence<String> {
        Slug.candidates(for: slug).lazy.map(NotePath.filename(stem:))
    }

    private func isInside(_ url: URL, _ folder: URL) -> Bool {
        url.resolvingSymlinksInPath().pathComponents.starts(with: folder.resolvingSymlinksInPath().pathComponents)
    }
}

// Renames for real, except for the calls numbered in `failures` (counting from 1), which throw instead
private final class ScriptedRename: Sendable {
    private let failures: [Int: CocoaError.Code]
    private let count = Mutex(0)

    init(failures: [Int: CocoaError.Code]) {
        self.failures = failures
    }

    var callCount: Int {
        count.withLock { $0 }
    }

    func rename(_ source: URL, _ destination: URL) throws {
        let call = count.withLock { count in
            count += 1
            return count
        }
        if let failure = failures[call] {
            throw CocoaError(failure)
        }
        try FileManager.default.moveItem(at: source, to: destination)
    }
}

private final class URLRecorder: Sendable {
    private let storage = Mutex<[URL]>([])

    var urls: [URL] {
        storage.withLock { $0 }
    }

    func record(_ url: URL) {
        storage.withLock { $0.append(url) }
    }
}
