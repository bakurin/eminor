#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorAppCore

    // Waits by yielding, not sleeping, because the work it waits for runs on the cooperative pool; the bound only
    // turns a hang into a failed expectation
    @MainActor
    private func yieldUntil(_ condition: () async -> Bool) async {
        var attempts = 0
        while !(await condition()), attempts < 5_000_000 {
            await Task.yield()
            attempts += 1
        }
    }

    @MainActor
    @Suite(.serialized)
    struct EditorSessionWatchTests {
        private static let acme =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
        private static let acmeChanged =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nchanged\n"
        private static let past = Date(timeIntervalSince1970: 1_000)

        private final class Flag: Sendable {
            private let state = Mutex(false)

            var isSet: Bool {
                state.withLock { $0 }
            }

            func set() {
                state.withLock { $0 = true }
            }
        }

        @MainActor private final class Watched {
            let session: EditorSession
            let store: FolderStore
            let continuation: AsyncStream<FolderChange>.Continuation
            let didTerminate = Flag()

            init(root: URL, fileAccess: some FileAccessCoordinating = PassThroughFileAccess(), open name: String? = nil)
                async throws
            {
                store = makeStore(root: root, fileAccess: fileAccess)
                session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                self.continuation = continuation
                let flag = didTerminate
                continuation.onTermination = { _ in flag.set() }
                await session.setNotesFolder(store, folderKey: "notes", changes: stream)
                if let name {
                    try await session.open(try NotePath(name))
                }
            }

            func send(_ paths: String...) throws {
                continuation.yield(.notes(Set(try paths.map { try NotePath($0) })))
            }

            // The consumer handles changes in order, so ending the stream and waiting for it proves that every
            // earlier change was handled
            func finishAndWait() async {
                continuation.finish()
                await waitUntil { !self.session.isWatching }
                await session.waitUntilIdle()
            }

            // Resolves once the index changed and the check of the open note that follows it ran
            func waitForIndexChange(after revision: Int) async {
                await waitUntil { self.session.indexRevision != revision }
                await session.waitUntilIdle()
            }

            func waitUntil(_ condition: () -> Bool) async {
                await yieldUntil(condition)
            }
        }

        @Test func aNoteWrittenBehindTheStoresBackAppearsAndBumpsTheIndexRevision() async throws {
            try await withTemporaryRoot { root in
                let watched = try await Watched(root: root)
                let revision = watched.session.indexRevision

                try writeNoteFile("new.md", "# New\n", in: root, modified: Self.past)
                try watched.send("new.md")
                await watched.waitForIndexChange(after: revision)

                #expect(await watched.store.summary(at: try NotePath("new.md")) != nil)
            }
        }

        @Test func aCleanOpenNoteReloadsWhenItsFileChanges() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision

                try writeNoteFile("acme.md", Self.acmeChanged, in: root, modified: Self.past)
                try watched.send("acme.md")
                await watched.waitForIndexChange(after: revision)

                #expect(watched.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aDirtyOpenNoteKeepsItsTextAndTheNextSaveWritesAConflictNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision
                watched.session.edit("# Acme\nmine\n", revision: watched.session.reloadRevision)

                try writeNoteFile("acme.md", Self.acmeChanged, in: root, modified: Self.past)
                try watched.send("acme.md")
                await watched.waitForIndexChange(after: revision)
                #expect(watched.session.content == .note(text: "# Acme\nmine\n", isDirty: true))

                #expect(await watched.session.saveNow())
                let conflictName = "acme (conflict 2100-01-01 00-00).md"
                #expect(watched.session.banner == .conflictSaved(try NotePath(conflictName)))
                #expect(try readNoteFile(conflictName, in: root).contains("changed"))
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("# Acme\nmine\n"))
            }
        }

        @Test func aDeletedOpenNoteIsMarkedDeletedElsewhere() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision

                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))
                try watched.send("acme.md")
                await watched.waitForIndexChange(after: revision)

                #expect(watched.session.banner == .deletedElsewhere)
                #expect(watched.session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func aCleanNoteThatReappearsAfterBeingDeletedIsNoLongerMarkedDeleted() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                var revision = watched.session.indexRevision

                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))
                try watched.send("acme.md")
                await watched.waitForIndexChange(after: revision)
                #expect(watched.session.banner == .deletedElsewhere)

                revision = watched.session.indexRevision
                try writeNoteFile("acme.md", Self.acmeChanged, in: root, modified: Self.past)
                try watched.send("acme.md")
                await watched.waitForIndexChange(after: revision)

                #expect(watched.session.banner == nil)
                #expect(watched.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aRenamedOpenNoteIsFollowedWithoutAFullScan() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                for number in 1...8 {
                    try writeNoteFile("other\(number).md", "# Other \(number)\n", in: root, modified: Self.past)
                }
                let watched = try await Watched(root: root, fileAccess: gate, open: "acme.md")
                let revision = watched.session.indexRevision
                let readsBefore = gate.readCount

                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md", directoryHint: .notDirectory),
                    to: root.appending(path: "renamed.md", directoryHint: .notDirectory)
                )
                try watched.send("acme.md", "renamed.md")
                await watched.waitForIndexChange(after: revision)

                // A full scan would read the eight other notes as well; following reads the moved note once
                #expect(gate.readCount - readsBefore <= 2)
                watched.session.edit("# Acme\nafter the move\n", revision: watched.session.reloadRevision)
                #expect(await watched.session.saveNow())
                #expect(try readNoteFile("renamed.md", in: root).hasSuffix("# Acme\nafter the move\n"))
                #expect(watched.session.banner == nil)
            }
        }

        @Test func aMoveReportedOnlyByTheOldPathIsStillFollowed() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision

                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md", directoryHint: .notDirectory),
                    to: root.appending(path: "renamed.md", directoryHint: .notDirectory)
                )
                try watched.send("acme.md")
                await watched.waitForIndexChange(after: revision)

                #expect(watched.session.indexRevision > revision)
                #expect(watched.session.banner == nil)
                watched.session.edit("# Acme\nafter the move\n", revision: watched.session.reloadRevision)
                #expect(await watched.session.saveNow())
                #expect(try readNoteFile("renamed.md", in: root).hasSuffix("# Acme\nafter the move\n"))
            }
        }

        @Test func aChangeSpelledDifferentlyFromTheOpenNotesPathStillReloadsIt() async throws {
            try await withTemporaryRoot { root in
                let composed = "caf\u{E9}.md"
                let decomposed = "cafe\u{301}.md"
                try writeNoteFile(composed, Self.acme, in: root, modified: Self.past)
                let onDisk = try FileManager.default.contentsOfDirectory(atPath: root.path).first {
                    $0.hasSuffix(".md")
                }
                let openName = try #require(onDisk)
                let watched = try await Watched(root: root, open: openName)
                let revision = watched.session.indexRevision

                try writeNoteFile(openName, Self.acmeChanged, in: root, modified: Self.past)
                try watched.send(openName == composed ? decomposed : composed)
                await watched.waitForIndexChange(after: revision)

                #expect(watched.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aChangeToAnotherNoteDoesNotReloadTheEditor() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision
                let reloads = watched.session.reloadRevision

                try writeNoteFile("b.md", "# B\nchanged\n", in: root, modified: Self.past)
                try watched.send("b.md")
                await watched.waitForIndexChange(after: revision)

                #expect(watched.session.reloadRevision == reloads)
                #expect(watched.session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func aChangeMadeDuringTheInitialScanIsAppliedAfterIt() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let store = makeStore(root: root, fileAccess: gate)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)

                gate.holdNext(.reading)
                let switching = Task { await session.setNotesFolder(store, folderKey: "notes", changes: stream) }
                await gate.waitUntilHeld()
                try writeNoteFile("late.md", "# Late\n", in: root, modified: Self.past)
                continuation.yield(.notes([try NotePath("late.md")]))
                gate.release()
                #expect(await switching.value == .switched)

                await yieldUntil { await store.summary(at: try! NotePath("late.md")) != nil }
                #expect(await store.summary(at: try NotePath("late.md")) != nil)
                continuation.finish()
            }
        }

        @Test func everythingArrivingDuringAHeldRescanIsIndexed() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let watched = try await Watched(root: root, fileAccess: gate)

                gate.holdNext(.reading)
                let rescanning = Task { await watched.session.rescanIndex() }
                await gate.waitUntilHeld()
                try writeNoteFile("late.md", "# Late\n", in: root, modified: Self.past)
                watched.continuation.yield(.everything)
                gate.release()
                await rescanning.value
                await watched.finishAndWait()

                #expect(await watched.store.summary(at: try NotePath("late.md")) != nil)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedSwitchEndsTheNewStreamAndKeepsTheOldConsumer() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                defer { restorePermissions(root) }
                watched.session.edit("# Acme\nunsaved\n", revision: watched.session.reloadRevision)
                try makeReadOnly(root)

                try await withTemporaryRoot { otherRoot in
                    let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                    let ended = Flag()
                    continuation.onTermination = { _ in ended.set() }
                    let otherStore = makeStore(root: otherRoot)

                    let result = await watched.session.setNotesFolder(otherStore, folderKey: "other", changes: stream)
                    #expect(result == .refused)
                    await watched.waitUntil { ended.isSet }
                    #expect(ended.isSet)
                }
                #expect(watched.session.isWatching)
                #expect(!watched.didTerminate.isSet)
            }
        }

        @Test(arguments: [false, true])
        func aSwitchToNoFolderOrAnUnscannableFolderEndsTheNewStream(isFolderMissing: Bool) async throws {
            try await withTemporaryRoot { root in
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                let ended = Flag()
                continuation.onTermination = { _ in ended.set() }
                let target =
                    isFolderMissing
                    ? makeStore(root: root.appending(path: "missing", directoryHint: .isDirectory)) : nil

                let result = await session.setNotesFolder(target, folderKey: "target", changes: stream)

                #expect(result == (isFolderMissing ? .unusable : .switched))
                await yieldUntil { ended.isSet }
                #expect(ended.isSet)
                #expect(!session.isWatching)
            }
        }

        @Test func aLateChangeForThePreviousStoreIsIgnoredAfterASwitch() async throws {
            try await withTemporaryRoot { root in
                try await withTemporaryRoot { otherRoot in
                    try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                    try writeNoteFile("other.md", Self.acme, in: otherRoot, modified: Self.past)
                    let watched = try await Watched(root: root, open: "acme.md")
                    let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                    let otherStore = makeStore(root: otherRoot)
                    let result = await watched.session.setNotesFolder(otherStore, folderKey: "other", changes: stream)
                    #expect(result == .switched)
                    await watched.session.waitUntilIdle()
                    let revision = watched.session.indexRevision
                    let reloads = watched.session.reloadRevision

                    try writeNoteFile("late.md", "# Late\n", in: root, modified: Self.past)
                    try watched.send("late.md")
                    await watched.waitUntil { watched.didTerminate.isSet }
                    continuation.finish()
                    await watched.session.waitUntilIdle()

                    #expect(watched.didTerminate.isSet)
                    #expect(watched.session.indexRevision == revision)
                    #expect(watched.session.reloadRevision == reloads)
                    #expect(await watched.store.summary(at: try NotePath("late.md")) == nil)
                }
            }
        }

        @Test func isWatchingFollowsTheStream() async throws {
            try await withTemporaryRoot { root in
                let plain = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                await plain.setNotesFolder(makeStore(root: root), folderKey: "notes")
                #expect(!plain.isWatching)

                let watched = try await Watched(root: root)
                #expect(watched.session.isWatching)
                watched.continuation.finish()
                await watched.waitUntil { !watched.session.isWatching }
                #expect(!watched.session.isWatching)
            }
        }

        @Test func aVanishedRootKeepsTheIndexAndTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision

                try FileManager.default.removeItem(at: root)
                watched.continuation.yield(.everything)
                try watched.send("acme.md")
                await watched.finishAndWait()

                #expect(watched.session.indexRevision == revision)
                #expect(watched.session.banner == nil)
                #expect(watched.session.content == .note(text: "# Acme\n", isDirty: false))
                #expect(await watched.store.summary(at: try NotePath("acme.md")) != nil)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            }
        }

        @Test func aRestoredRootRecoversOnEverything() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision

                try FileManager.default.removeItem(at: root)
                watched.continuation.yield(.everything)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try writeNoteFile("back.md", "# Back\n", in: root, modified: Self.past)
                watched.continuation.yield(.everything)
                await watched.waitForIndexChange(after: revision)

                #expect(await watched.store.summary(at: try NotePath("back.md")) != nil)
                #expect(watched.session.banner == nil)
            }
        }
    }
#endif
