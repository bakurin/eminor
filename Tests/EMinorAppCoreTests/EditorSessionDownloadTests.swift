#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionDownloadTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let later = Date(timeIntervalSince1970: 2_000)
        private static let acme =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
        private static let acmeChanged =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nchanged\n"
        private static let downloaded = EditorSession.Content.note(text: "# Acme\n", isDirty: false)

        private func acmePath() throws -> NotePath {
            try NotePath("acme.md")
        }

        // A note that is not downloaded when the folder is scanned
        private func evictedNote(
            in root: URL,
            fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
            changes: AsyncStream<FolderChange>? = nil
        ) async throws -> (fixture: SessionFixture, availability: FakeContentAvailability, file: URL) {
            let file = try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let fixture = await SessionFixture(
                root: root,
                fileAccess: fileAccess,
                contentAvailability: availability,
                changes: changes
            )
            return (fixture, availability, file)
        }

        private func finish(_ continuation: AsyncStream<FolderChange>.Continuation, _ session: EditorSession) async {
            continuation.finish()
            await waitUntil { !session.isWatching }
            await session.waitUntilIdle()
        }

        // MARK: Opening

        @Test func openingANotDownloadedNoteShowsThePlaceholderAndOpensItOnceTheTickFindsItLocal() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                await fixture.session.waitUntilDownloadRequestsSettled()

                try await fixture.session.open(try acmePath())

                #expect(fixture.session.content == .downloading(try acmePath()))
                #expect(fixture.session.panelTitle == .text("acme"))
                await waitUntil { availability.requests.filter { $0 == file.path }.count >= 2 }
                availability.setLocal(true, at: file)
                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()
                #expect(fixture.session.content == Self.downloaded)
            }
        }

        @Test func theTickKeepsCheckingWhileTheContentIsNotLocal() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())

                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()
                #expect(fixture.session.content == .downloading(try acmePath()))

                availability.setLocal(true, at: file)
                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()
                #expect(fixture.session.content == Self.downloaded)
            }
        }

        @Test func aWatchedChangeOpensTheNoteWithoutTheClock() async throws {
            try await withTemporaryRoot { root in
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                let (fixture, availability, file) = try await evictedNote(in: root, changes: stream)
                try await fixture.session.open(try acmePath())
                availability.setLocal(true, at: file)

                continuation.yield(.notes([try acmePath()], metadataOnly: []))
                await finish(continuation, fixture.session)

                #expect(fixture.session.content == Self.downloaded)
            }
        }

        @Test func aMetadataOnlyChangeOfAListedNotDownloadedNoteOpensItAndFillsInTheIndex() async throws {
            try await withTemporaryRoot { root in
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                let (fixture, availability, file) = try await evictedNote(in: root, changes: stream)
                try await fixture.session.open(try acmePath())
                availability.setLocal(true, at: file)

                continuation.yield(.notes([], metadataOnly: [try acmePath()]))
                await finish(continuation, fixture.session)

                #expect(fixture.session.content == Self.downloaded)
                let summary = try #require(await fixture.store.summary(at: try acmePath()))
                #expect(summary.isDownloaded)
                #expect(summary.title == "Acme")
            }
        }

        @Test func theTickOpeningTheNoteFillsInTheIndexAndBumpsItsRevision() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())
                let revision = fixture.session.indexRevision
                availability.setLocal(true, at: file)

                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()

                let summary = try #require(await fixture.store.summary(at: try acmePath()))
                #expect(summary.isDownloaded)
                #expect(summary.title == "Acme")
                #expect(fixture.session.indexRevision > revision)
            }
        }

        @Test func aMetadataOnlyChangeRunsTheCheckWhileThePlaceholderIsShown() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let availability = FakeContentAvailability()
                let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
                let fixture = await SessionFixture(root: root, contentAvailability: availability, changes: stream)
                availability.setLocal(false, at: file)
                try await fixture.session.open(try acmePath())
                #expect(fixture.session.content == .downloading(try acmePath()))
                availability.setLocal(true, at: file)

                continuation.yield(.notes([], metadataOnly: [try acmePath()]))
                await finish(continuation, fixture.session)

                #expect(fixture.session.content == Self.downloaded)
            }
        }

        @Test func showingThePanelChecksWithoutTheClock() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())
                availability.setLocal(true, at: file)

                await fixture.session.panelDidShow()

                #expect(fixture.session.content == Self.downloaded)
            }
        }

        @Test func aRefusedRequestReadsTheNoteAndOpensItWhenTheReadReturns() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (fixture, availability, file) = try await evictedNote(in: root, fileAccess: gated)
                availability.refusesRequests = true
                gated.holdNext(.reading)

                try await fixture.session.open(try acmePath())
                await gated.waitUntilHeld()
                #expect(fixture.session.content == .downloading(try acmePath()))
                availability.setLocal(true, at: file)
                gated.release()

                await waitUntil { fixture.session.content == Self.downloaded }
            }
        }

        @Test func changingTheNotesFolderIgnoresAReadStillRunningForTheOpenedNote() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (fixture, availability, file) = try await evictedNote(in: root, fileAccess: gated)
                availability.refusesRequests = true
                gated.holdNext(.reading)
                try await fixture.session.open(try acmePath())
                await gated.waitUntilHeld()

                await fixture.session.setNotesFolder(nil, folderKey: "")
                availability.setLocal(true, at: file)
                gated.release()
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .noFolder)
                #expect(fixture.session.openedNoteDownloads.isEmpty)
            }
        }

        // MARK: Requests

        private func threeNotesTwoEvicted(
            in root: URL
        ) async throws -> (fixture: SessionFixture, availability: FakeContentAvailability, first: URL, second: URL) {
            let first = try writeNoteFile("a.md", "# A\n", in: root)
            let second = try writeNoteFile("b.md", "# B\n", in: root)
            try writeNoteFile("c.md", "# C\n", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: first)
            availability.setLocal(false, at: second)
            let fixture = await SessionFixture(root: root, contentAvailability: availability)
            await fixture.session.waitUntilDownloadRequestsSettled()
            return (fixture, availability, first, second)
        }

        @Test func eachNotDownloadedNoteIsRequestedAfterTheFirstScan() async throws {
            try await withTemporaryRoot { root in
                let (_, availability, first, second) = try await threeNotesTwoEvicted(in: root)

                #expect(availability.requests.sorted() == [first.path, second.path])
            }
        }

        @Test func aNoteEvictedAgainIsNotRequestedAgainForTheSameFolder() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, first, _) = try await threeNotesTwoEvicted(in: root)

                await fixture.session.rescanIndex()
                availability.setLocal(true, at: first)
                await fixture.session.rescanIndex()
                availability.setLocal(false, at: first)
                await fixture.session.rescanIndex()
                await fixture.session.waitUntilDownloadRequestsSettled()

                #expect(availability.requests.count == 2)
            }
        }

        @Test func changingTheNotesFolderRequestsTheNotDownloadedNotesAgain() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, first, second) = try await threeNotesTwoEvicted(in: root)

                let other = makeStore(root: root, contentAvailability: availability)
                await fixture.session.setNotesFolder(other, folderKey: "other")
                await fixture.session.waitUntilDownloadRequestsSettled()

                #expect(Set(availability.requests) == [first.path, second.path])
                #expect(availability.requests.count == 4)
            }
        }

        @Test func aDownloadingNoteThatVanishesKeepsItsPlaceholder() async throws {
            try await withTemporaryRoot { root in
                let (fixture, _, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())

                try FileManager.default.removeItem(at: file)
                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .downloading(try acmePath()))
            }
        }

        @Test func aDownloadedNoteThatCannotBeDecodedShowsTheUnreadablePlaceholder() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())

                try Data([0xFF, 0xFE, 0xFD]).write(to: file)
                availability.setLocal(true, at: file)
                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .unreadable(try acmePath()))
            }
        }

        // MARK: Leaving

        @Test func switchingToAnotherNoteCancelsTheTickAndWritesNothing() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())
                availability.setLocal(true, at: file)

                try await fixture.session.newNote()
                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .note(text: "", isDirty: false))
                #expect(try readNoteFile("acme.md", in: root) == Self.acme)
                #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["acme.md"])
            }
        }

        @Test func switchingTheFolderCancelsTheTick() async throws {
            try await withTemporaryRoot { root in
                let (fixture, availability, file) = try await evictedNote(in: root)
                try await fixture.session.open(try acmePath())
                availability.setLocal(true, at: file)

                await fixture.session.setNotesFolder(nil, folderKey: "")
                fixture.clock.advance(by: .seconds(2))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .noFolder)
            }
        }

        @Test func openingByRefShowsThePlaceholderAndReportsThePath() async throws {
            try await withTemporaryRoot { root in
                let (fixture, _, _) = try await evictedNote(in: root)

                let opened = try await fixture.session.open(ref: "acme.md")

                #expect(opened.path == (try acmePath()))
                #expect(opened.id == nil)
                #expect(fixture.session.content == .downloading(try acmePath()))
            }
        }

        @Test func theLastNoteAtLaunchShowsThePlaceholderWhenNotDownloaded() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", "# Acme\n", in: root, modified: Self.past)
                let uiState = InMemoryUIState()
                let first = EditorSession(clock: ManualClock(), uiState: uiState)
                await first.setNotesFolder(makeStore(root: root), folderKey: "notes")
                try await first.open(try acmePath())
                let availability = FakeContentAvailability()
                availability.setLocal(false, at: file)

                let second = EditorSession(clock: ManualClock(), uiState: uiState)
                await second.setNotesFolder(
                    makeStore(root: root, contentAvailability: availability),
                    folderKey: "notes"
                )

                #expect(second.content == .downloading(try acmePath()))
            }
        }

        // MARK: Tags

        @Test func editingTagsOfANotDownloadedNoteFailsAndWritesNothing() async throws {
            try await withTemporaryRoot { root in
                let (fixture, _, _) = try await evictedNote(in: root)

                await #expect(throws: NoteMetadataEditError.notDownloaded) {
                    try await fixture.session.setTags([try EMinorCore.Tag("work")], of: try acmePath())
                }

                #expect(try readNoteFile("acme.md", in: root) == Self.acme)
            }
        }

        // MARK: Open note that becomes not local

        @Test func theOpenNoteBecomingNotLocalKeepsItsTextAndIsComparedAgainOnceLocal() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let availability = FakeContentAvailability()
                let fixture = await SessionFixture(root: root, contentAvailability: availability)
                try await fixture.session.open(try acmePath())
                availability.setLocal(false, at: file)
                try writeNoteFile("acme.md", Self.acmeChanged, in: root, modified: Self.later)

                await fixture.session.panelDidShow()
                #expect(fixture.session.content == Self.downloaded)

                availability.setLocal(true, at: file)
                await fixture.session.panelDidShow()
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aDirtyNoteThatIsMovedAndEvictedKeepsItsText() async throws {
            try await withTemporaryRoot { root in
                let availability = FakeContentAvailability()
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root, contentAvailability: availability)
                try await fixture.session.open(try acmePath())
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md"),
                    to: root.appending(path: "moved.md")
                )
                availability.setLocal(false, at: root.appending(path: "moved.md"))

                await fixture.session.panelDidShow()

                #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: true))
                #expect(!noteFileExists("acme.md", in: root))
            }
        }
    }
#endif
