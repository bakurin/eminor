#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionTests {
        private static let noteText =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nbody\n"

        private func path(_ name: String) throws -> NotePath {
            try NotePath(name)
        }

        @Test func contentIsLoadingUntilTheFirstFolderIsSet() {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            #expect(session.content == .loading)
        }

        @Test func noFolderShowsThePlaceholder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "none")
            #expect(session.content == .noFolder)
        }

        @Test func openingShowsTheBodyWithoutFrontmatterAndSavingRestoresIt() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try path("acme.md"))
                #expect(fixture.session.content == .note(text: "# Acme\nbody\n", isDirty: false))

                fixture.session.edit("# Acme\nbody\nmore\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                let saved = try readNoteFile("acme.md", in: root)
                #expect(
                    saved.hasPrefix("---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n")
                )
                #expect(saved.hasSuffix("---\n# Acme\nbody\nmore\n"))
                #expect(fixture.session.content == .note(text: "# Acme\nbody\nmore\n", isDirty: false))
            }
        }

        @Test func anEditSavesAfterHalfASecondAndNotBefore() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("acme.md"))

                fixture.session.edit("# Acme\nchanged\n", revision: fixture.session.reloadRevision)
                fixture.clock.advance(by: .milliseconds(499))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root) == Self.noteText)
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: true))

                fixture.clock.advance(by: .milliseconds(1))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("---\n# Acme\nchanged\n"))
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aSecondEditRestartsTheWait() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("acme.md"))
                let revision = fixture.session.reloadRevision

                fixture.session.edit("# Acme\none\n", revision: revision)
                fixture.clock.advance(by: .milliseconds(400))
                fixture.session.edit("# Acme\ntwo\n", revision: revision)
                fixture.clock.advance(by: .milliseconds(400))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root) == Self.noteText)

                fixture.clock.advance(by: .milliseconds(100))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("---\n# Acme\ntwo\n"))
            }
        }

        @Test func saveNowSavesAtOnceAndCancelsThePendingAutosave() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("acme.md"))

                fixture.session.edit("# Acme\nnow\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("---\n# Acme\nnow\n"))

                let revisionBefore = fixture.session.indexRevision
                fixture.clock.advance(by: .seconds(1))
                await fixture.session.waitUntilIdle()
                #expect(fixture.session.indexRevision == revisionBefore)
            }
        }

        @Test func aNewNoteWritesNothingWhileItsFirstLineIsTyped() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision

                fixture.session.edit("Shopping", revision: revision)
                fixture.clock.advance(by: .seconds(5))
                await fixture.session.waitUntilIdle()

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries.isEmpty)
            }
        }

        @Test func aLineBreakAfterTheFirstLineCreatesOneFileNamedAfterIt() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision

                fixture.session.edit("Shopping list\n", revision: revision)
                await fixture.session.waitUntilIdle()
                fixture.session.edit("Shopping list\nmilk", revision: revision)
                await fixture.session.waitUntilIdle()

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries == ["shopping-list.md"])
                #expect(fixture.session.content == .note(text: "Shopping list\nmilk", isDirty: true))
                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("shopping-list.md", in: root).hasSuffix("---\n\nShopping list\nmilk"))
            }
        }

        @Test func aLeadingLineBreakAloneCreatesNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                fixture.session.edit("\n", revision: fixture.session.reloadRevision)
                await fixture.session.waitUntilIdle()

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries.isEmpty)
            }
        }

        @Test func saveNowCreatesANewNoteWithoutALineBreak() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                fixture.session.edit("Quick thought", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries == ["quick-thought.md"])
            }
        }

        @Test func onReloadTellsWhetherTheTextIsANewVersionOfTheNoteAlreadyShown() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                var selections: [NoteReload.Selection] = []
                fixture.session.onReload = { reload in selections.append(reload.selection) }

                try await fixture.session.open(try path("a.md"))
                try await fixture.session.open(try path("b.md"))
                try writeNoteFile("b.md", "# B\nmore\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                await fixture.session.panelDidShow()

                #expect(selections == [.start, .start, .keep])
            }
        }

        @Test func editsNeverChangeTheReloadRevisionButOpenAndSwitchDoAndCallOnReloadOnce() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                var reloads: [(String, Int)] = []
                fixture.session.onReload = { reload in reloads.append((reload.text, reload.revision)) }

                try await fixture.session.open(try path("a.md"))
                let revision = fixture.session.reloadRevision
                #expect(reloads.count == 1)
                #expect(reloads.first?.0 == "# A\n")
                #expect(reloads.first?.1 == revision)

                fixture.session.edit("# A\nx", revision: revision)
                fixture.session.edit("# A\nxy", revision: revision)
                #expect(fixture.session.reloadRevision == revision)
                #expect(reloads.count == 1)

                try await fixture.session.open(try path("b.md"))
                #expect(fixture.session.reloadRevision == revision + 1)
                #expect(reloads.count == 2)
                #expect(reloads.last?.0 == "# B\n")
            }
        }

        @Test func aNoteOverTheSizeLimitShowsThePlaceholder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let clock = ManualClock()
                let session = EditorSession(clock: clock, uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                try await session.open(try path("big.md"))

                #expect(session.content == .tooLarge(try path("big.md")))
            }
        }

        @Test func aNoteThatIsNotUTF8IsUnreadable() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("bad.md", Data([0xFF, 0xFE, 0x41]), in: root)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try path("bad.md"))

                #expect(fixture.session.content == .unreadable(try path("bad.md")))
            }
        }

        @Test func shownNoteRevisionBumpsWhenAnotherNoteIsShown() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                var revision = session.shownNoteRevision
                try await session.open(try path("a.md"))
                #expect(session.shownNoteRevision == revision + 1)

                revision = session.shownNoteRevision
                try await session.newNote()
                #expect(session.shownNoteRevision == revision + 1)

                revision = session.shownNoteRevision
                try await session.openExisting(try path("big.md"))
                #expect(session.shownNoteRevision == revision + 1)

                revision = session.shownNoteRevision
                await session.setNotesFolder(makeStore(root: root), folderKey: "other")
                #expect(session.shownNoteRevision > revision)
            }
        }

        @Test func shownNoteRevisionStaysWhenTheSameNoteIsReloadedOrFollowedOrNewNoteRepeats() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("a.md"))
                let revision = fixture.session.shownNoteRevision

                try writeNoteFile("a.md", "# A\nmore\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                await fixture.session.panelDidShow()
                #expect(fixture.session.content == .note(text: "# A\nmore\n", isDirty: false))
                try FileManager.default.moveItem(
                    at: root.appending(path: "a.md", directoryHint: .notDirectory),
                    to: root.appending(path: "renamed.md", directoryHint: .notDirectory)
                )
                await fixture.session.panelDidShow()
                #expect(fixture.session.shownNoteRevision == revision)

                try await fixture.session.newNote()
                let afterNew = fixture.session.shownNoteRevision
                try await fixture.session.newNote()
                #expect(fixture.session.shownNoteRevision == afterNew)
            }
        }

        @Test func openExistingOpensTheNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)

                try await fixture.session.openExisting(try path("a.md"))

                #expect(fixture.session.content == .note(text: "# A\n", isDirty: false))
            }
        }

        @Test func openExistingOfAMissingFileFailsAndKeepsTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try path("a.md"))
                let revision = fixture.session.shownNoteRevision

                await #expect(throws: OpenError.store(.notFound(try path("gone.md")))) {
                    try await fixture.session.openExisting(try path("gone.md"))
                }

                #expect(fixture.session.content == .note(text: "# A\n", isDirty: false))
                #expect(fixture.session.shownNoteRevision == revision)
            }
        }

        @Test func openExistingOfATooLargeNoteShowsThePlaceholder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                try await session.openExisting(try path("big.md"))

                #expect(session.content == .tooLarge(try path("big.md")))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func openExistingWithARefusedLeaveThrowsAndKeepsTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try path("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
                defer {
                    // Cleanup of the temporary root needs write access again; a failure only leaves a temp folder
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
                }

                await #expect(throws: OpenError.leave(.couldNotSave)) {
                    try await fixture.session.openExisting(try path("b.md"))
                }

                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
            }
        }

        @Test func rescanIndexListsANoteWrittenAfterTheFolderWasSet() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                try writeNoteFile("late.md", "# Late\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let indexRevision = fixture.session.indexRevision
                #expect(await fixture.store.summary(at: try path("late.md")) == nil)

                await fixture.session.rescanIndex()

                #expect(await fixture.store.summary(at: try path("late.md")) != nil)
                #expect(fixture.session.indexRevision == indexRevision + 1)
            }
        }

        @Test func rescanIndexWithoutAStoreDoesNothing() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "none")
            let indexRevision = session.indexRevision

            await session.rescanIndex()

            #expect(session.indexRevision == indexRevision)
        }

        @Test func aFailedRescanLeavesTheIndexAndItsRevisionUnchanged() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                let before = await fixture.store.summaries()
                let indexRevision = fixture.session.indexRevision
                try FileManager.default.removeItem(at: root)

                await fixture.session.rescanIndex()

                #expect(await fixture.store.summaries() == before)
                #expect(fixture.session.indexRevision == indexRevision)
            }
        }

        @Test func aRescanAfterAFolderSwitchScansTheNewStore() async throws {
            try await withTemporaryRoot { first in
                try await withTemporaryRoot { second in
                    let fixture = await SessionFixture(root: first)
                    let secondStore = makeStore(root: second)
                    await fixture.session.setNotesFolder(secondStore, folderKey: "second")
                    try writeNoteFile("late.md", "# Late\n", in: second, modified: Date(timeIntervalSince1970: 1_000))

                    await fixture.session.rescanIndex()

                    #expect(await secondStore.summary(at: try path("late.md")) != nil)
                }
            }
        }
    }

    @MainActor
    @Suite(.serialized)
    struct EditorSessionRescanConcurrencyTests {
        @Test func aRescanRequestedWhileOneIsInFlightWaitsForItInsteadOfScanningAgain() async throws {
            try await withTemporaryRoot { root in
                for name in ["a.md", "b.md", "c.md"] {
                    try writeNoteFile(name, "# \(name)\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                }
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let readsBefore = gate.readCount
                gate.holdNext(.reading)

                let first = Task { await fixture.session.rescanIndex() }
                await gate.waitUntilHeld()
                let secondStarted = Flag()
                let second = Task {
                    secondStarted.isSet = true
                    await fixture.session.rescanIndex()
                }
                // The task goes on to its wait without suspending after it set the flag
                await waitUntil { secondStarted.isSet }
                gate.release()
                await first.value
                await second.value
                let coalescedReads = gate.readCount - readsBefore

                let readsBeforeReference = gate.readCount
                await fixture.session.rescanIndex()
                let singleScanReads = gate.readCount - readsBeforeReference

                #expect(singleScanReads > 0)
                #expect(coalescedReads == singleScanReads)
            }
        }

        @Test func aCancelledCallerDoesNotCancelTheScan() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let revision = fixture.session.indexRevision
                gate.holdNext(.reading)

                let caller = Task { await fixture.session.rescanIndex() }
                await gate.waitUntilHeld()
                caller.cancel()
                gate.release()
                await caller.value

                #expect(fixture.session.indexRevision == revision + 1)
            }
        }

        @Test func aScanOfTheOldFolderThatFinishesAfterASwitchChangesNothing() async throws {
            try await withTemporaryRoot { oldRoot in
                try await withTemporaryRoot { newRoot in
                    try writeNoteFile("a.md", "# A\n", in: oldRoot, modified: Date(timeIntervalSince1970: 1_000))
                    try writeNoteFile("b.md", "# B\n", in: newRoot, modified: Date(timeIntervalSince1970: 1_000))
                    let gate = GatedFileAccess()
                    let fixture = await SessionFixture(root: oldRoot, fileAccess: gate)
                    let newStore = makeStore(root: newRoot)
                    gate.holdNext(.reading)

                    let oldScan = Task { await fixture.session.rescanIndex() }
                    await gate.waitUntilHeld()
                    _ = await fixture.session.setNotesFolder(newStore, folderKey: "other")
                    let revisionAfterSwitch = fixture.session.indexRevision
                    gate.release()
                    await oldScan.value

                    #expect(fixture.session.indexRevision == revisionAfterSwitch)

                    try writeNoteFile("c.md", "# C\n", in: newRoot, modified: Date(timeIntervalSince1970: 2_000))
                    await fixture.session.rescanIndex()

                    #expect(fixture.session.indexRevision == revisionAfterSwitch + 1)
                    #expect(await newStore.summaries().map(\.path.description).contains("c.md"))
                }
            }
        }
    }
#endif
