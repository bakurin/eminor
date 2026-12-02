#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct EditorSessionConflictVersionTests {
        private static let acme =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
        private static let acmeChanged =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nchanged\n"
        private static let otherDeviceText =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nother device\n"
        private static let past = Date(timeIntervalSince1970: 1_000)
        // 2025-06-15T15:06:40Z
        private static let versionDate = Date(timeIntervalSince1970: 1_750_000_000)
        private static let conflictName = "acme (conflict 2025-06-15 15-06).md"

        @MainActor private final class Watched {
            let session: EditorSession
            let store: FolderStore
            let source = FakeConflictVersions()
            let root: URL
            let continuation: AsyncStream<FolderChange>.Continuation
            private(set) var failures = 0

            init(
                root: URL,
                fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
                open name: String? = nil,
                versionsOf existing: [String] = []
            ) async throws {
                self.root = root
                store = makeStore(root: root, fileAccess: fileAccess, conflictVersions: source)
                session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                self.continuation = continuation
                session.onConflictVersionFailure = { [unowned self] _ in failures += 1 }
                for name in existing {
                    addVersion(to: name)
                }
                await session.setNotesFolder(store, folderKey: "notes", changes: stream)
                await session.waitUntilConflictSweepSettled()
                if let name {
                    try await session.open(try NotePath(name))
                }
            }

            func addVersion(_ text: String = otherDeviceText, to name: String) {
                source.setVersions(
                    [FakeConflictVersions.Version(text, modificationDate: versionDate)],
                    at: root.appending(path: name, directoryHint: .notDirectory)
                )
            }

            func send(_ paths: String..., metadataOnly: String...) throws {
                continuation.yield(
                    .notes(
                        Set(try paths.map { try NotePath($0) }),
                        metadataOnly: Set(try metadataOnly.map { try NotePath($0) })
                    )
                )
            }

            // The consumer handles changes in order, so ending the stream and waiting for it proves that every
            // earlier change was handled
            func finishAndWait() async {
                continuation.finish()
                await waitUntil { !self.session.isWatching }
                await session.waitUntilIdle()
            }
        }

        @MainActor
        private static func waitUntil(_ condition: @MainActor () -> Bool) async {
            var attempts = 0
            while !condition(), attempts < 5_000_000 {
                await Task.yield()
                attempts += 1
            }
        }

        @Test func aVersionOfTheOpenNoteGivesAConflictNoteAndTheBanner() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let revision = watched.session.indexRevision

                watched.addVersion(to: "acme.md")
                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()

                #expect(watched.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
                #expect(try readNoteFile(Self.conflictName, in: root).contains("other device"))
                #expect(watched.session.indexRevision == revision + 1)
                #expect(await watched.store.summary(at: try NotePath(Self.conflictName))?.isConflictNote == true)
            }
        }

        @Test func theBannerSurvivesAReloadOfTheOpenNoteInTheSameBatch() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")

                try writeNoteFile("acme.md", Self.acmeChanged, in: root, modified: Self.past)
                watched.addVersion(to: "acme.md")
                try watched.send("acme.md")
                await watched.finishAndWait()

                #expect(watched.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
                #expect(watched.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
            }
        }

        @Test func aDirtyOpenNoteKeepsItsTextWhenAVersionArrives() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                watched.session.edit("# Acme\nmine\n", revision: watched.session.reloadRevision)

                watched.addVersion(to: "acme.md")
                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()

                #expect(watched.session.content == .note(text: "# Acme\nmine\n", isDirty: true))
                #expect(watched.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
                #expect(try readNoteFile("acme.md", in: root) == Self.acme)
            }
        }

        @Test(.enabled(if: getuid() != 0), arguments: [EditorSession.Banner.saveFailed, .leaveRefused])
        func aBannerThatAlreadyOwnsTheNoteIsKept(_ expected: EditorSession.Banner) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                watched.session.edit("# Acme\nmine\n", revision: watched.session.reloadRevision)
                try makeReadOnly(root)
                defer { restorePermissions(root) }
                switch expected {
                case .leaveRefused:
                    await #expect(throws: LeaveError.couldNotSave) {
                        try await watched.session.open(try NotePath("other.md"))
                    }
                default:
                    #expect(await watched.session.saveNow() == false)
                }
                #expect(watched.session.banner == expected)
                restorePermissions(root)

                watched.addVersion(to: "acme.md")
                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()

                #expect(watched.session.banner == expected)
                #expect(try readNoteFile(Self.conflictName, in: root).contains("other device"))
            }
        }

        @Test func aVersionOfAnotherNoteIsIndexedWithoutABanner() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try writeNoteFile("other.md", Self.acme.replacing("77", with: "78"), in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")

                watched.addVersion(to: "other.md")
                try watched.send(metadataOnly: "other.md")
                await watched.finishAndWait()

                #expect(watched.session.banner == nil)
                #expect(await watched.store.summary(at: try NotePath("other (conflict 2025-06-15 15-06).md")) != nil)
            }
        }

        @Test func aMetadataOnlyBatchWithoutConflictsChangesNothingAndReadsNothing() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, fileAccess: gate, open: "acme.md")
                let revision = watched.session.indexRevision
                let readsBefore = gate.readCount
                let lookupsBefore = watched.source.lookups.count

                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()

                #expect(watched.session.indexRevision == revision)
                #expect(gate.readCount == readsBefore)
                #expect(
                    watched.source.lookups.dropFirst(lookupsBefore) == [watched.root.appending(path: "acme.md").path]
                )
                #expect(watched.source.resolutions.isEmpty)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailureIsReportedOnceAndEveryNextBatchRetries() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                watched.addVersion(to: "acme.md")
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                try watched.send(metadataOnly: "acme.md")
                try watched.send(metadataOnly: "acme.md")
                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()

                #expect(watched.failures == 1)
                #expect(watched.source.resolutions.count == 3)
                #expect(watched.session.banner == nil)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aVersionThatFailedIsKeptByTheNextBatchOnceTheFolderIsWritableAgain() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                watched.addVersion(to: "acme.md")
                try makeReadOnly(root)
                defer { restorePermissions(root) }
                try watched.send(metadataOnly: "acme.md")
                await Self.waitUntil { watched.failures == 1 }

                restorePermissions(root)
                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()

                #expect(watched.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
                #expect(watched.source.unresolvedVersions(at: root.appending(path: "acme.md")).isEmpty)
            }
        }

        @Test func aSweepAfterSettingTheFolderKeepsVersionsAScanCannotSee() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, versionsOf: ["acme.md"])

                #expect(try readNoteFile(Self.conflictName, in: root).contains("other device"))
                #expect(await watched.store.summary(at: try NotePath(Self.conflictName))?.isConflictNote == true)
                #expect(watched.session.indexRevision == 2)
            }
        }

        @Test func aSweepAfterRescanIndexBumpsTheRevisionWhenItWrites() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root)
                let revision = watched.session.indexRevision

                await watched.session.rescanIndex()
                await watched.session.waitUntilConflictSweepSettled()
                #expect(watched.session.indexRevision == revision + 1)

                watched.addVersion(to: "acme.md")
                await watched.session.rescanIndex()
                await watched.session.waitUntilConflictSweepSettled()
                #expect(watched.session.indexRevision == revision + 3)
                #expect(try readNoteFile(Self.conflictName, in: root).contains("other device"))
            }
        }

        @Test func aSweepAfterAnEverythingBatchKeepsVersions() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")

                watched.addVersion(to: "acme.md")
                watched.continuation.yield(.everything)
                await watched.finishAndWait()
                await watched.session.waitUntilConflictSweepSettled()
                await watched.session.waitUntilIdle()

                #expect(try readNoteFile(Self.conflictName, in: root).contains("other device"))
                #expect(watched.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
            }
        }

        @Test func followingAMovedNoteDoesNotSweep() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let lookups = watched.source.lookups.count

                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md"),
                    to: root.appending(path: "renamed.md")
                )
                await watched.session.panelDidShow()
                await watched.session.waitUntilConflictSweepSettled()

                #expect(watched.session.content == .note(text: "# Acme\n", isDirty: false))
                #expect(watched.source.lookups.count == lookups)
            }
        }

        @Test func switchingFoldersMidSweepChangesNothingForTheNewFolder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let first = try await Watched(root: root, versionsOf: ["acme.md"])
                try await withTemporaryRoot { other in
                    try writeNoteFile("zeta.md", Self.acme.replacing("77", with: "79"), in: other, modified: Self.past)
                    let second = makeStore(root: other, conflictVersions: first.source)
                    await first.session.setNotesFolder(second, folderKey: "other", changes: nil)
                    await first.session.waitUntilConflictSweepSettled()
                    let revision = first.session.indexRevision

                    first.addVersion(to: "acme.md")
                    await first.session.rescanIndex()
                    await first.session.waitUntilConflictSweepSettled()

                    #expect(await second.summaries().map(\.path.description) == ["zeta.md"])
                    #expect(first.session.indexRevision == revision + 1)
                    #expect(first.session.banner == nil)
                }
            }
        }

        @Test func aVersionNotYetLocalIsRetriedWhenThePanelShows() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                let url = root.appending(path: "acme.md", directoryHint: .notDirectory)
                watched.source.setVersions(
                    [FakeConflictVersions.Version(Self.otherDeviceText, hasLocalContents: false)],
                    at: url
                )
                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()
                #expect(await watched.store.summaries().count == 1)

                watched.source.setVersions(
                    [FakeConflictVersions.Version(Self.otherDeviceText, modificationDate: Self.versionDate)],
                    at: url
                )
                await watched.session.panelDidShow()

                #expect(try readNoteFile(Self.conflictName, in: root).contains("other device"))
                #expect(watched.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
            }
        }

        @Test func aSilentlyUnresolvableVersionGivesOneNoteAcrossABatchAndASweep() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let watched = try await Watched(root: root, open: "acme.md")
                watched.source.resolvesSilently = true
                watched.addVersion(to: "acme.md")

                try watched.send(metadataOnly: "acme.md")
                await watched.finishAndWait()
                await watched.session.rescanIndex()
                await watched.session.waitUntilConflictSweepSettled()

                let conflictNotes = await watched.store.summaries().filter(\.isConflictNote)
                #expect(conflictNotes.count == 1)
                #expect(watched.source.resolutions.count == 2)
            }
        }
    }
#endif
