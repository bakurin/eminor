import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreScanTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let otherIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a78"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    // 2024-06-04T12:00:00Z
    private static let middle = Date(timeIntervalSince1970: 1_717_502_400)
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)
    private static let noteText = "---\nid: \(idText)\ntags: [work, acme]\n---\n# Acme\n\nbody\n"

    // MARK: Scan

    @Test func scanListsEveryNoteOfAMixedTree() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("inbox.md", Self.noteText, in: root, modified: Self.middle)
            try writeNoteFile("work/clients/big corp.md", "Call notes\n", in: root, modified: Self.late)
            try writeNoteFile("broken.md", "---\nid: nope\n---\n\nbroken body\n", in: root)
            try writeNoteFile("binary.md", Data([0xFF, 0xFE, 0x0A]), in: root)
            try writeNoteFile(".trash/old.md", Self.noteText, in: root)
            try writeNoteFile("notes.txt", "text", in: root)
            let store = makeStore(root: root)

            try await store.scan()

            let summaries = await store.summaries()
            #expect(
                try summaries.map(\.path) == paths("binary.md", "broken.md", "inbox.md", "work/clients/big corp.md")
            )
            let inbox = try #require(await store.summary(at: try NotePath("inbox.md")))
            #expect(inbox.id == NoteID(Self.idText))
            #expect(inbox.title == "Acme")
            #expect(inbox.tags == (try tags("work", "acme")))
            #expect(inbox.updated == Self.middle)
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("inbox.md")))
            let plain = try #require(await store.summary(at: try NotePath("work/clients/big corp.md")))
            #expect(plain.id == nil)
            #expect(plain.title == "Call notes")
            #expect(plain.created == Self.late)
            let broken = try #require(await store.summary(at: try NotePath("broken.md")))
            #expect(broken.isFrontmatterInvalid)
            #expect(broken.title == "broken body")
            let binary = try #require(await store.summary(at: try NotePath("binary.md")))
            #expect(!binary.isReadable)
            #expect(binary.title == "binary")
        }
    }

    @Test func scanGivesADuplicateIDToTheEarliestCreatedNote() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let store = makeStore(root: root)

            try await store.scan()

            try await expectOwner("acme.md", in: store)
            try await expectNonOwner("acme copy.md", in: store)
        }
    }

    #if canImport(Darwin)
        // A Finder copy keeps the frontmatter and the modification time; only its birth time is later. Its path
        // sorts before the original's, so the birth time alone decides
        @Test func scanGivesADuplicateIDToTheOriginalOfAFinderCopy() async throws {
            try await withTemporaryRoot { root in
                let original = try writeNoteFile("acme.md", Self.noteText, in: root)
                let copy = try writeNoteFile("acme copy.md", Self.noteText, in: root)
                try setDates(birth: Self.early, modified: Self.late, of: original)
                try setDates(birth: Self.middle, modified: Self.late, of: copy)
                let store = makeStore(root: root)

                try await store.scan()

                try await expectOwner("acme.md", in: store)
                try await expectNonOwner("acme copy.md", in: store)
            }
        }

        // The owner's path is gone after the folder rename, so the rescan re-elects the id by birth time
        @Test func aLaterScanAfterAFolderRenameGivesTheIDToTheOriginal() async throws {
            try await withTemporaryRoot { root in
                let original = try writeNoteFile("work/acme.md", Self.noteText, in: root)
                let copy = try writeNoteFile("work/acme copy.md", Self.noteText, in: root)
                try setDates(birth: Self.early, modified: Self.late, of: original)
                try setDates(birth: Self.middle, modified: Self.late, of: copy)
                let store = makeStore(root: root)
                try await store.scan()
                try renameFile("work", to: "clients", in: root)

                try await store.scan()

                try await expectOwner("clients/acme.md", in: store)
                try await expectNonOwner("clients/acme copy.md", in: store)
            }
        }
    #endif

    @Test func aSecondScanPicksUpExternalChangesAndKeepsSessionOwners() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.middle)
            try writeNoteFile("changed.md", "Before\n", in: root)
            try writeNoteFile("deleted.md", "Gone soon\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("changed.md", "After\n", in: root)
            try FileManager.default.removeItem(at: root.appending(component: "deleted.md"))
            try writeNoteFile("work/new.md", "New\n", in: root)
            try await store.scan()

            #expect(
                try await store.summaries().map(\.path) == paths("acme copy.md", "acme.md", "changed.md", "work/new.md")
            )
            try await expectOwner("acme.md", in: store)
            try await expectNonOwner("acme copy.md", in: store)
            #expect(await store.summary(at: try NotePath("changed.md"))?.title == "After")
            // A fresh scan would prefer the copy, so the owner above was kept by the session rule
            let freshStore = makeStore(root: root)
            try await freshStore.scan()
            try await expectOwner("acme copy.md", in: freshStore)
        }
    }

    @Test func aFailedScanKeepsThePreviousIndex() async throws {
        try await withTemporaryRoot { root in
            let notesRoot = root.appending(component: "notes")
            try writeNoteFile("notes/acme.md", Self.noteText, in: root)
            let store = makeStore(root: notesRoot)
            try await store.scan()

            try FileManager.default.removeItem(at: notesRoot)
            await #expect(throws: StoreError.self) {
                try await store.scan()
            }

            #expect(try await store.summaries().map(\.path) == paths("acme.md"))
        }
    }

    // One file without read permission must not hide every other note. The superuser can read any file
    @Test(.enabled(if: getuid() != 0))
    func aNoteThatCannotBeReadIsListedAsUnreadable() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let secret = try writeNoteFile("secret.md", "---\nid: \(Self.otherIDText)\n---\n# Secret\n", in: root)
            try setPermissions(0o000, of: secret)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o644, of: secret)
            }
            let store = makeStore(root: root)

            try await store.scan()

            #expect(try await store.summaries().map(\.path) == paths("acme.md", "secret.md"))
            let summary = try #require(await store.summary(at: try NotePath("secret.md")))
            #expect(!summary.isReadable)
            #expect(summary.title == "secret")
            #expect(summary.id == nil)
            #expect(await store.path(for: try #require(NoteID(Self.otherIDText))) == nil)
            await #expect(throws: StoreError.io(secret, reason: "read file")) {
                try await store.load(try NotePath("secret.md"))
            }
        }
    }

    @Test(.enabled(if: getuid() != 0))
    func refreshListsANoteThatBecameUnreadable() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: file)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o644, of: file)
            }

            try await store.refresh(try NotePath("acme.md"))

            let summary = try #require(await store.summary(at: try NotePath("acme.md")))
            #expect(!summary.isReadable)
            #expect(summary.title == "acme")
            #expect(summary.id == NoteID(Self.idText))
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme.md")))
        }
    }

    // A read failure can be transient, such as a sync provider error; a copy must not take the id meanwhile
    @Test(.enabled(if: getuid() != 0), arguments: [false, true])
    func anOwnerThatBrieflyCannotBeReadKeepsItsID(throughRefresh: Bool) async throws {
        try await withTemporaryRoot { root in
            let owner = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            let id = try #require(NoteID(Self.idText))
            let ownerPath = try NotePath("acme.md")
            try setPermissions(0o000, of: owner)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o644, of: owner)
            }

            if throughRefresh {
                try await store.refresh(ownerPath)
            } else {
                try await store.scan()
            }
            #expect(await store.summary(at: ownerPath)?.isReadable == false)
            #expect(await store.path(for: id) == ownerPath)
            try await expectNonOwner("acme copy.md", in: store)

            try setPermissions(0o644, of: owner)
            if throughRefresh {
                try await store.refresh(ownerPath)
            } else {
                try await store.scan()
            }
            #expect(await store.summary(at: ownerPath)?.isReadable == true)
            #expect(await store.path(for: id) == ownerPath)
            try await expectNonOwner("acme copy.md", in: store)
        }
    }

    // Another app can delete a note between finding it and reading it
    @Test func aNoteDeletedBeforeItIsReadIsSkippedDroppedOrNotFound() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let gone = try writeNoteFile("gone.md", "Gone\n", in: root)
            let fileAccess = RecordingFileAccess()
            fileAccess.setHook { access in
                if access == .reading(gone.path) {
                    // A failure leaves the file in place, so it is listed and the expectations fail
                    try? FileManager.default.removeItem(at: gone)
                }
            }
            let store = makeStore(root: root, fileAccess: fileAccess)

            try await store.scan()
            #expect(try await store.summaries().map(\.path) == paths("acme.md"))

            try writeNoteFile("gone.md", "Gone\n", in: root)
            fileAccess.setHook(nil)
            try await store.refresh(try NotePath("gone.md"))
            #expect(try await store.summaries().map(\.path) == paths("acme.md", "gone.md"))
            fileAccess.setHook { access in
                if access == .reading(gone.path) {
                    // A failure leaves the file in place, so it stays listed and the expectations fail
                    try? FileManager.default.removeItem(at: gone)
                }
            }
            try await store.refresh(try NotePath("gone.md"))
            #expect(try await store.summaries().map(\.path) == paths("acme.md"))

            try writeNoteFile("gone.md", "Gone\n", in: root)
            await #expect(throws: StoreError.notFound(try NotePath("gone.md"))) {
                try await store.load(try NotePath("gone.md"))
            }
        }
    }

    @Test func aCancelledTaskStopsTheScan() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await store.scan()
            }

            await #expect(throws: CancellationError.self) {
                try await task.value
            }
            #expect(await store.summaries().isEmpty)
        }
    }

    @Test func scanReadsEveryNoteThroughACoordinatedRead() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            try writeNoteFile("work/plan.md", "Plan\n", in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            try await store.scan()

            #expect(
                fileAccess.accesses == [
                    .reading(root.appending(component: "acme.md").path),
                    .reading(root.appending(path: "work/plan.md").path),
                ]
            )
        }
    }

    // On Apple platforms the temporary folder is reached through `/var`, a symbolic link to `/private/var`
    @Test func aRootGivenThroughAnExplicitSymbolicLinkIsResolved() async throws {
        try await withTemporaryRoot { root in
            try await withTemporaryRoot { other in
                try writeNoteFile("work/acme.md", Self.noteText, in: root)
                let link = other.appending(component: "notes")
                try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
                let store = makeStore(root: link)

                try await store.scan()

                #expect(try await store.summaries().map(\.path) == paths("work/acme.md"))
            }
        }
    }

    // On Apple platforms the temporary folder is reached through `/var`, a symbolic link to `/private/var`
    @Test func aRootGivenThroughASymbolicLinkIsResolved() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            let unresolved = FileManager.default.temporaryDirectory.appending(component: root.lastPathComponent)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: unresolved, fileAccess: fileAccess)

            try await store.scan()
            _ = try await store.load(try NotePath("work/acme.md"))

            #expect(try await store.summaries().map(\.path) == paths("work/acme.md"))
            let expected = RecordingFileAccess.Access.reading(root.appending(path: "work/acme.md").path)
            #expect(fileAccess.accesses == [expected, expected])
        }
    }

    // MARK: Refresh

    @Test func refreshAddsANewFile() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("work/acme.md", Self.noteText, in: root)

            try await store.refresh(try NotePath("work/acme.md"))

            try await expectOwner("work/acme.md", in: store)
            #expect(await store.summary(at: try NotePath("work/acme.md"))?.title == "Acme")
        }
    }

    @Test func refreshUpdatesAChangedFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("acme.md", "---\nid: \(Self.idText)\ntags: [home]\n---\nRenamed\n", in: root)

            try await store.refresh(try NotePath("acme.md"))

            let summary = try #require(await store.summary(at: try NotePath("acme.md")))
            #expect(summary.title == "Renamed")
            #expect(summary.tags == (try tags("home")))
            #expect(summary.id == NoteID(Self.idText))
        }
    }

    @Test func refreshDropsADeletedFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.removeItem(at: root.appending(component: "acme.md"))

            try await store.refresh(try NotePath("acme.md"))

            #expect(await store.summaries().isEmpty)
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == nil)
        }
    }

    @Test func refreshOfAPathThatNeverExistedChangesNothing() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()

            try await store.refresh(try NotePath("work/missing.md"))

            #expect(try await store.summaries().map(\.path) == paths("acme.md"))
        }
    }

    @Test func refreshDropsAFileReplacedByASymbolicLinkOrAFolder() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("link.md", Self.noteText, in: root)
            try writeNoteFile("folder.md", "Folder\n", in: root)
            try writeNoteFile("target.md", "Target\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.removeItem(at: root.appending(component: "link.md"))
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link.md"),
                withDestinationURL: root.appending(component: "target.md")
            )
            try FileManager.default.removeItem(at: root.appending(component: "folder.md"))
            try writeNoteFile("folder.md/inside.md", "Inside\n", in: root)

            try await store.refresh(try NotePath("link.md"))
            try await store.refresh(try NotePath("folder.md"))

            #expect(try await store.summaries().map(\.path) == paths("target.md"))
        }
    }

    @Test func aDuplicateCopyAddedMidSessionDoesNotTakeTheID() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.early)

            try await store.refresh(try NotePath("acme copy.md"))

            try await expectOwner("acme.md", in: store)
            try await expectNonOwner("acme copy.md", in: store)
        }
    }

    @Test(arguments: [true, false])
    func anExternallyRenamedNoteKeepsItsID(isNewPathRefreshedFirst: Bool) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            try writeNoteFile("other.md", "---\nid: \(Self.otherIDText)\n---\nOther\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.createDirectory(
                at: root.appending(component: "clients"),
                withIntermediateDirectories: false
            )
            try FileManager.default.moveItem(
                at: root.appending(component: "acme.md"),
                to: root.appending(path: "clients/acme corp.md")
            )
            let refreshOrder =
                isNewPathRefreshedFirst ? ["clients/acme corp.md", "acme.md"] : ["acme.md", "clients/acme corp.md"]

            for path in refreshOrder {
                try await store.refresh(try NotePath(path))
            }

            try await expectOwner("clients/acme corp.md", in: store)
            #expect(try await store.summaries().map(\.path) == paths("clients/acme corp.md", "other.md"))
        }
    }

    // The old path still holds the id while the new one is refreshed, so a copy elsewhere cannot take it over
    @Test func anExternallyRenamedOwnerRefreshedNewPathFirstKeepsTheIDOverACopy() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.early)
            let store = makeStore(root: root)
            try await store.scan()
            try await expectOwner("acme copy.md", in: store)
            try FileManager.default.moveItem(
                at: root.appending(component: "acme copy.md"),
                to: root.appending(component: "work.md")
            )

            try await store.refresh(try NotePath("work.md"))
            try await store.refresh(try NotePath("acme copy.md"))

            try await expectOwner("work.md", in: store)
            try await expectNonOwner("acme.md", in: store)
        }
    }

    // Both new paths arrive in one batch and the copy would win a re-election; only the renamed file is the owner's
    @Test(arguments: [
        ["acme corp copy.md", "acme corp.md", "acme.md"],
        ["acme corp.md", "acme corp copy.md", "acme.md"],
    ])
    func aRenamedOwnerKeepsItsIDOverACopyAddedInTheSameBatch(refreshOrder: [String]) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try renameFile("acme.md", to: "acme corp.md", in: root)
            try writeNoteFile("acme corp copy.md", Self.noteText, in: root, modified: Self.early)

            for path in refreshOrder {
                try await store.refresh(try NotePath(path))
            }

            #expect(try await store.summaries().map(\.path) == paths("acme corp copy.md", "acme corp.md"))
            try await expectOwner("acme corp.md", in: store)
            try await expectNonOwner("acme corp copy.md", in: store)
        }
    }

    @Test func aFolderRenameKeepsTheIDWithTheOriginalWhenItsCopyIsRefreshedFirst() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("work/acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try renameFile("work", to: "clients", in: root)

            for path in ["clients/acme copy.md", "clients/acme.md", "work/acme copy.md", "work/acme.md"] {
                try await store.refresh(try NotePath(path))
            }

            #expect(try await store.summaries().map(\.path) == paths("clients/acme copy.md", "clients/acme.md"))
            try await expectOwner("clients/acme.md", in: store)
            try await expectNonOwner("clients/acme copy.md", in: store)
        }
    }

    // Without the same file behind the new path, the old path keeps the id until it is dropped and the id re-elected
    @Test func aRenamedOwnerRewrittenThroughANewFileGetsTheIDOnceTheOldPathIsDropped() async throws {
        try await withTemporaryRoot { root in
            let original = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let ownerIdentity = try fileIdentity(original)
            let store = makeStore(root: root)
            try await store.scan()
            try renameFile("acme.md", to: "acme corp.md", in: root)
            let renamed = root.appending(component: "acme corp.md")
            try Data(Self.noteText.utf8).write(to: renamed, options: .atomic)
            #expect(try fileIdentity(renamed) != ownerIdentity)

            try await store.refresh(try NotePath("acme corp.md"))

            try await expectOwner("acme.md", in: store)
            try await expectNonOwner("acme corp.md", in: store)
            try await store.refresh(try NotePath("acme.md"))
            #expect(try await store.summaries().map(\.path) == paths("acme corp.md"))
            try await expectOwner("acme corp.md", in: store)
        }
    }

    // A hard link is the owner's file under a second name while the first one still exists
    @Test func aHardLinkToTheOwnerIsADuplicate() async throws {
        try await withTemporaryRoot { root in
            let original = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.linkItem(at: original, to: root.appending(component: "link.md"))

            try await store.refresh(try NotePath("link.md"))

            #expect(try await store.summaries().map(\.path) == paths("acme.md", "link.md"))
            try await expectOwner("acme.md", in: store)
            try await expectNonOwner("link.md", in: store)
        }
    }

    #if canImport(Darwin)
        // The new path carries no readable id, so only the file behind it ties it to the owner; otherwise dropping
        // the old path would leave the copy as the only carrier
        @Test(.enabled(if: getuid() != 0))
        func aRenamedOwnerThatCannotBeReadAtItsNewPathKeepsItsID() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
                try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
                let store = makeStore(root: root)
                try await store.scan()
                let renamed = root.appending(component: "acme corp.md")
                try FileManager.default.moveItem(at: root.appending(component: "acme.md"), to: renamed)
                try setPermissions(0o000, of: renamed)
                defer {
                    // Without this the temporary root cannot be removed; a leftover there affects no other test
                    try? setPermissions(0o644, of: renamed)
                }

                try await store.refresh(try NotePath("acme corp.md"))
                try await store.refresh(try NotePath("acme.md"))

                #expect(await store.summary(at: try NotePath("acme corp.md"))?.isReadable == false)
                try await expectOwner("acme corp.md", in: store)
                try setPermissions(0o644, of: renamed)
                try await store.refresh(try NotePath("acme corp.md"))
                #expect(try await store.summaries().map(\.path) == paths("acme copy.md", "acme corp.md"))
                try await expectOwner("acme corp.md", in: store)
                try await expectNonOwner("acme copy.md", in: store)
            }
        }
    #endif

    // The copy would win a re-election, so only re-keying the owner's entry keeps the id with it
    @Test(arguments: [["Acme.md"], ["acme.md"], ["acme.md", "Acme.md"], ["Acme.md", "acme.md"]])
    func anExternalCaseOnlyRenameReKeysTheEntry(refreshedPaths: [String]) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("copy.md", Self.noteText, in: root, modified: Self.early)
            try await store.refresh(try NotePath("copy.md"))
            try renameFile("acme.md", to: "Acme.md", in: root)

            for path in refreshedPaths {
                try await store.refresh(try NotePath(path))
            }

            #expect(try await store.summaries().map(\.path) == paths("Acme.md", "copy.md"))
            try await expectOwner("Acme.md", in: store)
            try await expectNonOwner("copy.md", in: store)
        }
    }

    @Test(.enabled(if: isTemporaryVolumeCaseSensitive))
    func refreshDropsAStaleSpellingWithoutTakingOverAnotherFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("Acme.md", "Other\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.removeItem(at: root.appending(component: "acme.md"))

            try await store.refresh(try NotePath("acme.md"))

            #expect(try await store.summaries().map(\.path) == paths("Acme.md"))
            #expect(await store.summary(at: try NotePath("Acme.md"))?.title == "Other")
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == nil)
        }
    }

    @Test func refreshUnderASymlinkedFolderIsAnInvalidPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("real/acme.md", Self.noteText, in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link"),
                withDestinationURL: root.appending(component: "real")
            )
            let store = makeStore(root: root)

            await #expect(throws: StoreError.invalidPath("link")) {
                try await store.refresh(try NotePath("link/acme.md"))
            }
            #expect(await store.summaries().isEmpty)
        }
    }

    @Test func refreshDropsANoteWhoseFolderWasReplacedByAFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.removeItem(at: root.appending(component: "work"))
            try writeNoteFile("work", "Not a folder\n", in: root)

            try await store.refresh(try NotePath("work/acme.md"))

            #expect(await store.summaries().isEmpty)
        }
    }

    // MARK: Load

    @Test func loadReturnsTheDocumentAndTheBytesOnDisk() async throws {
        try await withTemporaryRoot { root in
            let text = "\u{FEFF}---\r\nid: \(Self.idText)\r\ntags: [work]\r\n---\r\n# Acme\r\n\r\nbody\r\n"
            try writeNoteFile("work/acme.md", text, in: root, modified: Self.late)
            let store = makeStore(root: root)

            let note = try await store.load(try NotePath("work/acme.md"))

            #expect(note.path == (try NotePath("work/acme.md")))
            #expect(note.loadedBytes == Data(text.utf8))
            expectSameBytes(note.document.serialized(), text)
            #expect(note.document.metadata.id == NoteID(Self.idText))
            #expect(note.document.body == "# Acme\n\nbody\n")
            #expect(note.effectiveCreated == Self.late)
        }
    }

    @Test func loadUsesTheFrontmatterCreatedAsTheEffectiveCreated() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "acme.md",
                "---\ncreated: 2023-11-14T22:13:20Z\n---\nbody\n",
                in: root,
                modified: Self.late
            )
            let store = makeStore(root: root)

            let note = try await store.load(try NotePath("acme.md"))

            #expect(note.effectiveCreated == Self.early)
        }
    }

    @Test func loadOfAMissingFileIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/other.md", Self.noteText, in: root)
            try writeNoteFile("file", "Not a folder\n", in: root)
            let store = makeStore(root: root)

            for path in ["acme.md", "work/acme.md", "missing/acme.md", "file/acme.md", "work/other.md/acme.md"] {
                let notePath = try NotePath(path)
                await #expect(throws: StoreError.notFound(notePath)) {
                    try await store.load(notePath)
                }
            }
        }
    }

    @Test func loadOfASymbolicLinkOrAFolderIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("target.md", Self.noteText, in: root)
            try writeNoteFile("archive.md/old.md", Self.noteText, in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link.md"),
                withDestinationURL: root.appending(component: "target.md")
            )
            let store = makeStore(root: root)

            for path in ["link.md", "archive.md"] {
                let notePath = try NotePath(path)
                await #expect(throws: StoreError.notFound(notePath)) {
                    try await store.load(notePath)
                }
            }
        }
    }

    @Test func loadUnderASymlinkedFolderIsAnInvalidPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("real/acme.md", Self.noteText, in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link"),
                withDestinationURL: root.appending(component: "real")
            )
            let store = makeStore(root: root)

            await #expect(throws: StoreError.invalidPath("link")) {
                try await store.load(try NotePath("link/acme.md"))
            }
        }
    }

    @Test func loadOfInvalidUTF8IsAnInvalidEncoding() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("binary.md", Data("Title ".utf8) + Data([0xFF, 0xFE, 0x0A]), in: root)
            let store = makeStore(root: root)
            let path = try NotePath("binary.md")

            await #expect(throws: StoreError.invalidEncoding(path)) {
                try await store.load(path)
            }
        }
    }

    @Test func loadReadsThroughOneCoordinatedRead() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            _ = try await store.load(try NotePath("work/acme.md"))

            #expect(fileAccess.accesses == [.reading(root.appending(path: "work/acme.md").path)])
        }
    }

    @Test(arguments: ["Work/Acme.md", "WORK/acme.md", "work/ACME.md"])
    func loadOfADifferentlyCasedPathLoadsTheNoteOnDisk(requested: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let note = try await store.load(try NotePath(requested))

            #expect(note.path == (try NotePath("work/acme.md")))
            #expect(note.loadedBytes == Data(Self.noteText.utf8))
            #expect(try await store.summaries().map(\.path) == paths("work/acme.md"))
        }
    }

    @Test func loadDoesNotAddAnIndexEntry() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)

            _ = try await store.load(try NotePath("acme.md"))

            #expect(await store.summaries().isEmpty)
        }
    }

    // MARK: Reading never writes (D7)

    @Test func scanRefreshAndLoadLeaveEveryFileUnchanged() async throws {
        try await withTemporaryRoot { root in
            let fixtures: [(String, Data)] = [
                ("full.md", Data(Self.noteText.utf8)),
                ("copy.md", Data(Self.noteText.utf8)),
                ("plain.md", Data("Plain text without frontmatter".utf8)),
                ("no id.md", Data("---\ntags: [a]\n---\nbody\n".utf8)),
                ("invalid.md", Data("---\nid: nope\n---\n\nbody\n".utf8)),
                ("crlf.md", Data("---\r\nid: \(Self.otherIDText)\r\n---\r\nbody\r\n".utf8)),
                ("bom.md", Data("\u{FEFF}# Title\n".utf8)),
                ("empty.md", Data()),
                ("work/binary.md", Data([0xFF, 0xFE, 0x0A])),
            ]
            for (path, data) in fixtures {
                try writeNoteFile(path, data, in: root, modified: Self.middle)
            }
            let before = try snapshot(of: root)
            let store = makeStore(root: root)

            try await store.scan()
            for (path, _) in fixtures {
                let notePath = try NotePath(path)
                try await store.refresh(notePath)
                // Loading the unreadable fixture throws; only the files matter here
                _ = try? await store.load(notePath)
            }

            #expect(try snapshot(of: root) == before)
            for (path, data) in fixtures {
                let file = root.appending(path: path)
                #expect(try Data(contentsOf: file) == data)
                #expect(try FileAttributes.read(at: file)?.modified == Self.middle)
            }
        }
    }

    // MARK: Helpers

    private func paths(_ descriptions: String...) throws -> [NotePath] {
        try descriptions.map { description in try NotePath(description) }
    }

    private func tags(_ names: String...) throws -> [EMinorCore.Tag] {
        try names.map { try EMinorCore.Tag($0) }
    }

    private func expectOwner(
        _ path: String,
        in store: FolderStore,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let notePath = try NotePath(path)
        let noteID = try #require(NoteID(Self.idText), sourceLocation: sourceLocation)
        let owner = try #require(await store.summary(at: notePath), sourceLocation: sourceLocation)
        #expect(owner.id == noteID, sourceLocation: sourceLocation)
        #expect(!owner.isDuplicateID, sourceLocation: sourceLocation)
        #expect(await store.path(for: noteID) == notePath, sourceLocation: sourceLocation)
    }

    private func expectNonOwner(
        _ path: String,
        in store: FolderStore,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let copy = try #require(await store.summary(at: try NotePath(path)), sourceLocation: sourceLocation)
        #expect(copy.id == nil, sourceLocation: sourceLocation)
        #expect(copy.isDuplicateID, sourceLocation: sourceLocation)
    }

    // Another app renaming the file; a plain rename also changes only the case of a name on case-insensitive volumes
    private func renameFile(_ source: String, to target: String, in root: URL) throws {
        guard rename(root.path + "/" + source, root.path + "/" + target) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func setPermissions(_ permissions: Int, of file: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
    }

    private func setDates(birth: Date, modified: Date, of file: URL) throws {
        try FileManager.default.setAttributes(
            [.creationDate: birth, .modificationDate: modified],
            ofItemAtPath: file.path
        )
    }

    // Every entry below the root, including hidden ones, with its size and modification time
    private func snapshot(of root: URL) throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        let fileManager = FileManager.default
        for relativePath in try fileManager.subpathsOfDirectory(atPath: root.path) {
            let attributes = try fileManager.attributesOfItem(atPath: root.appending(path: relativePath).path)
            let size = (attributes[.size] as? Int).map(String.init) ?? "?"
            let modified = (attributes[.modificationDate] as? Date).map { "\($0.timeIntervalSince1970)" } ?? "?"
            result[relativePath] = [size, modified]
        }
        return result
    }
}
