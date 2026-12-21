#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct PanelOverlaysTests {
        private static let past = Date(timeIntervalSince1970: 1_000)

        private func makeOverlays(in root: URL) async throws -> (overlays: PanelOverlays, session: EditorSession) {
            try writeNoteFile("acme.md", "# Acme\n", in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root)
            try await fixture.session.open(try NotePath("acme.md"))
            let switcher = SwitcherModel(session: fixture.session)
            switcher.setNotesStore(fixture.store)
            let overlays = PanelOverlays(
                session: fixture.session,
                switcher: switcher,
                noteInfo: NoteInfoModel(session: fixture.session)
            )
            return (overlays, fixture.session)
        }

        private func makeOverlays(for session: EditorSession, store: FolderStore? = nil) -> PanelOverlays {
            let switcher = SwitcherModel(session: session)
            if let store {
                switcher.setNotesStore(store)
            }
            return PanelOverlays(
                session: session,
                switcher: switcher,
                noteInfo: NoteInfoModel(session: session)
            )
        }

        // MARK: Show in Finder target

        @Test func revealablePathIsTheEditorNoteWhileTheSwitcherIsClosed() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)

                #expect(overlays.revealablePath == (try NotePath("acme.md")))
            }
        }

        @Test func revealablePathIsNilForANewNoteWithoutAFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                #expect(makeOverlays(for: fixture.session).revealablePath == nil)
            }
        }

        @Test func revealablePathAppearsOnceANewNoteIsSaved() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                try await fixture.session.newNote()
                let overlays = makeOverlays(for: fixture.session)
                #expect(overlays.revealablePath == nil)

                fixture.session.edit("# Fresh\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                #expect(overlays.revealablePath != nil)
                #expect(overlays.revealablePath == fixture.session.shownNotePath)
            }
        }

        @Test func revealablePathIsNilWithoutAFolder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "")

            #expect(session.content == .noFolder)
            #expect(makeOverlays(for: session).revealablePath == nil)
        }

        @Test func revealablePathIsNilBeforeAFolderIsSet() {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())

            #expect(session.content == .loading)
            #expect(makeOverlays(for: session).revealablePath == nil)
        }

        @Test func revealablePathIsTheTooLargePlaceholdersNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")
                try await session.open(try NotePath("big.md"))

                #expect(session.content == .tooLarge(try NotePath("big.md")))
                #expect(makeOverlays(for: session).revealablePath == (try NotePath("big.md")))
            }
        }

        @Test func revealablePathIsTheUnreadablePlaceholdersNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("bad.md", Data([0xFF, 0xFE, 0x41]), in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("bad.md"))

                #expect(fixture.session.content == .unreadable(try NotePath("bad.md")))
                #expect(makeOverlays(for: fixture.session).revealablePath == (try NotePath("bad.md")))
            }
        }

        @Test func revealablePathIsTheDownloadingPlaceholdersNote() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", "# Acme\n", in: root, modified: Self.past)
                let availability = FakeContentAvailability()
                availability.setLocal(false, at: file)
                let fixture = await SessionFixture(root: root, contentAvailability: availability)
                try await fixture.session.open(try NotePath("acme.md"))

                #expect(fixture.session.content == .downloading(try NotePath("acme.md")))
                #expect(makeOverlays(for: fixture.session).revealablePath == (try NotePath("acme.md")))
            }
        }

        @Test func revealablePathIsTheSwitchersSelectionWhileItIsOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                await session.rescanIndex()
                await overlays.toggleSwitcher()
                overlays.switcher.select(try NotePath("other.md"))

                #expect(overlays.revealablePath == (try NotePath("other.md")))
            }
        }

        @Test func revealablePathIsTheSwitchersSelectionWhenTheEditorNoteIsNew() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", "# Acme\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                let overlays = makeOverlays(for: fixture.session, store: fixture.store)
                #expect(overlays.revealablePath == nil)

                await overlays.toggleSwitcher()

                #expect(overlays.revealablePath == (try NotePath("acme.md")))
            }
        }

        @Test func revealablePathIsTheSwitchersSelectionOverAPlaceholder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                let store = makeStore(root: root)
                await session.setNotesFolder(store, folderKey: "notes")
                try await session.open(try NotePath("big.md"))
                let overlays = makeOverlays(for: session, store: store)
                await session.rescanIndex()
                await overlays.toggleSwitcher()
                overlays.switcher.select(try NotePath("other.md"))

                #expect(session.content == .tooLarge(try NotePath("big.md")))
                #expect(overlays.revealablePath == (try NotePath("other.md")))
            }
        }

        @Test func revealablePathIsNilInAnEmptySwitcher() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.setQuery("zzzzzz")

                #expect(overlays.revealablePath == nil)
            }
        }

        @Test func revealablePathIsNilWhileTheTagFieldIsOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.beginTagEdit()
                #expect(overlays.switcher.tagField != nil)

                #expect(overlays.revealablePath == nil)
            }
        }

        @Test func togglingMarkdownModeClosesOverlaysAndSwitchesTheMode() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()
                #expect(overlays.noteInfo.isPresented)

                let initial = session.mode

                overlays.toggleMarkdownMode()

                #expect(!overlays.isAnyPresented)
                #expect(session.mode != initial)
                overlays.toggleMarkdownMode()
                #expect(session.mode == initial)
            }
        }

        @Test func togglingMarkdownModeWithoutANoteKeepsTheOverlays() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let session = EditorSession(clock: fixture.clock, uiState: fixture.uiState)
                let overlays = makeOverlays(for: session, store: fixture.store)
                await overlays.toggleSwitcher()
                let initial = session.mode

                overlays.toggleMarkdownMode()

                #expect(overlays.switcher.isPresented)
                #expect(session.mode == initial)
            }
        }

        @Test func goingBackAndForwardClosesOverlaysOnceANoteIsShown() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                try await session.open(try NotePath("other.md"))

                await overlays.toggleNoteInfo()
                #expect(await overlays.goBack() == .opened)
                #expect(!overlays.isAnyPresented)

                await overlays.showSwitcher()
                #expect(overlays.switcher.isPresented)
                #expect(await overlays.goForward() == .opened)
                #expect(!overlays.isAnyPresented)
            }
        }

        @Test func goingBackAndForwardWithAnEmptyStackLeavesTheOverlaysOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()

                #expect(await overlays.goBack() == .nothingToOpen)
                #expect(await overlays.goForward() == .nothingToOpen)

                #expect(overlays.noteInfo.isPresented)
            }
        }

        @Test func goingBackWithOnlyStaleEntriesLeavesTheOverlaysOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                try await session.open(try NotePath("other.md"))
                try FileManager.default.removeItem(at: root.appendingPathComponent("acme.md"))
                await overlays.toggleNoteInfo()

                #expect(await overlays.goBack() == .nothingToOpen)

                #expect(overlays.noteInfo.isPresented)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func goingBackWhenTheOpenNoteCannotBeSavedLeavesTheOverlaysOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                try await session.open(try NotePath("other.md"))
                session.edit("# Other\nunsaved\n", revision: session.reloadRevision)
                try makeReadOnly(root)
                defer { restorePermissions(root) }
                await overlays.toggleNoteInfo()

                #expect(await overlays.goBack() == .refused)

                #expect(overlays.noteInfo.isPresented)
            }
        }

        @Test func moveToTrashActsOnTheEditorNoteWhileTheSwitcherIsClosed() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                #expect(overlays.canTrash)

                #expect(await overlays.moveToTrash())

                #expect(session.content == .note(text: "", isDirty: false))
                #expect(noteFileExists(".trash/acme.md", in: root))
            }
        }

        @Test func moveToTrashActsOnTheSwitchersSelectionWhileItIsOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                await session.rescanIndex()
                await overlays.toggleSwitcher()
                overlays.switcher.select(try NotePath("other.md"))

                #expect(await overlays.moveToTrash())

                #expect(overlays.switcher.isPresented)
                #expect(noteFileExists(".trash/other.md", in: root))
                #expect(session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func moveToTrashWithTheTagFieldOpenTrashesNothing() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.beginTagEdit()
                #expect(!overlays.canTrash)

                #expect(await overlays.moveToTrash())

                #expect(!noteFileExists(".trash/acme.md", in: root))
                #expect(session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func moveToTrashInAnEmptySwitcherReportsFailureAndKeepsTheEditorNote() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.setQuery("zzzzzz")
                #expect(!overlays.canTrash)

                #expect(await overlays.moveToTrash() == false)

                #expect(session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func pinFollowsTheEditorNoteWhileTheSwitcherIsClosed() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                #expect(overlays.canTogglePin)
                #expect(!overlays.isTargetPinned)

                #expect(await overlays.togglePin())

                #expect(overlays.isTargetPinned)
                #expect(session.isCurrentPinned)
                #expect(try readNoteFile("acme.md", in: root).contains("pinned: true"))
            }
        }

        @Test func pinFollowsTheSwitchersSelectionWhileItIsOpen() async throws {
            try await withTemporaryRoot { root in
                let (overlays, session) = try await makeOverlays(in: root)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                await session.rescanIndex()
                await overlays.toggleSwitcher()
                overlays.switcher.select(try NotePath("other.md"))
                #expect(overlays.canTogglePin)
                #expect(!overlays.isTargetPinned)

                #expect(await overlays.togglePin())

                #expect(overlays.isTargetPinned)
                #expect(try readNoteFile("other.md", in: root).contains("pinned: true"))
                #expect(try !readNoteFile("acme.md", in: root).contains("pinned"))
                #expect(!session.isCurrentPinned)
            }
        }

        @Test func pinWithTheTagFieldOpenDoesNothingAndIsNotAFailure() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.beginTagEdit()
                #expect(!overlays.canTogglePin)

                #expect(await overlays.togglePin())

                #expect(try !readNoteFile("acme.md", in: root).contains("pinned"))
            }
        }

        @Test func pinReportsFailureWhenTheSwitcherHasNoSelection() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.setQuery("zzzzzz")
                #expect(!overlays.canTogglePin)
                #expect(!overlays.isTargetPinned)

                #expect(await overlays.togglePin() == false)
            }
        }

        @Test func pinReportsFailureForAnEditorNoteWithoutAFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let overlays = PanelOverlays(
                    session: fixture.session,
                    switcher: SwitcherModel(session: fixture.session),
                    noteInfo: NoteInfoModel(session: fixture.session)
                )
                #expect(!overlays.canTogglePin)

                #expect(await overlays.togglePin() == false)
            }
        }

        @Test func openingTheSwitcherClosesTheNoteInfo() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()
                #expect(overlays.noteInfo.isPresented)

                await overlays.toggleSwitcher()

                #expect(overlays.switcher.isPresented)
                #expect(!overlays.noteInfo.isPresented)
            }
        }

        @Test func showingTheSwitcherOpensAClosedSwitcher() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)

                await overlays.showSwitcher()

                #expect(overlays.switcher.isPresented)
            }
        }

        @Test func showingTheSwitcherKeepsAnOpenSwitcherWithItsQueryAndSelection() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acorn.md", "# Acorn\n", in: root, modified: Self.past)
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.setQuery("ac")
                overlays.switcher.moveSelection(by: 1)
                let selected = overlays.switcher.selectedPath
                let first = overlays.switcher.results.first?.path
                #expect(selected != first)

                await overlays.showSwitcher()

                #expect(overlays.switcher.isPresented)
                #expect(overlays.switcher.query == "ac")
                #expect(overlays.switcher.selectedPath == selected)
            }
        }

        @Test func showingTheSwitcherClosesTheNoteInfoFirst() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()
                #expect(overlays.noteInfo.isPresented)

                await overlays.showSwitcher()

                #expect(overlays.switcher.isPresented)
                #expect(!overlays.noteInfo.isPresented)
            }
        }

        @Test func showingTheSwitcherDoesNothingWithoutAFolder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let overlays = PanelOverlays(
                session: session,
                switcher: SwitcherModel(session: session),
                noteInfo: NoteInfoModel(session: session)
            )

            await overlays.showSwitcher()

            #expect(!overlays.switcher.isPresented)
        }

        @Test func showingTheSwitcherKeepsTheConflictsOnlyMode() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.showConflicts()

                await overlays.showSwitcher()

                #expect(overlays.switcher.isPresented)
                #expect(overlays.switcher.isConflictsOnly)
            }
        }

        @Test func showingConflictsClosesTheNoteInfoAndOpensTheConflictsOnlySwitcher() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()
                #expect(overlays.noteInfo.isPresented)

                await overlays.showConflicts()

                #expect(overlays.switcher.isPresented)
                #expect(overlays.switcher.isConflictsOnly)
                #expect(!overlays.noteInfo.isPresented)
            }
        }

        @Test func dismissingAllEndsConflictsOnly() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.showConflicts()

                overlays.dismissAll()

                #expect(!overlays.switcher.isConflictsOnly)
            }
        }

        @Test func openingTheNoteInfoClosesTheSwitcher() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()

                await overlays.toggleNoteInfo()

                #expect(overlays.noteInfo.isPresented)
                #expect(!overlays.switcher.isPresented)
            }
        }

        @Test func openingTheNoteInfoDiscardsTheTagField() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.beginTagEdit()
                #expect(overlays.switcher.tagField != nil)

                await overlays.toggleNoteInfo()

                #expect(overlays.switcher.tagField == nil)
                #expect(!overlays.switcher.isPresented)
            }
        }

        @Test func togglingClosesAnOpenOverlay() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()
                await overlays.toggleNoteInfo()
                #expect(!overlays.isAnyPresented)

                await overlays.toggleSwitcher()
                await overlays.toggleSwitcher()
                #expect(!overlays.isAnyPresented)
            }
        }

        @Test func escapeClosesTheTagFieldThenTheSwitcher() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                overlays.switcher.beginTagEdit()

                #expect(overlays.handleEscape())
                #expect(overlays.switcher.tagField == nil)
                #expect(overlays.switcher.isPresented)

                #expect(overlays.handleEscape())
                #expect(!overlays.switcher.isPresented)
            }
        }

        @Test func escapeClosesTheNoteInfo() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleNoteInfo()

                #expect(overlays.handleEscape())
                #expect(!overlays.noteInfo.isPresented)
            }
        }

        @Test func escapeWithNothingOpenReturnsFalse() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)

                #expect(!overlays.handleEscape())
            }
        }

        @Test func noteInfoDoesNothingWithoutANote() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let overlays = PanelOverlays(
                session: session,
                switcher: SwitcherModel(session: session),
                noteInfo: NoteInfoModel(session: session)
            )

            await overlays.toggleNoteInfo()

            #expect(!overlays.isAnyPresented)
        }

        @Test func dismissAllClosesBothOverlays() async throws {
            try await withTemporaryRoot { root in
                let (overlays, _) = try await makeOverlays(in: root)
                await overlays.toggleSwitcher()
                #expect(overlays.isAnyPresented)

                overlays.dismissAll()
                #expect(!overlays.isAnyPresented)

                await overlays.toggleNoteInfo()
                overlays.dismissAll()
                #expect(!overlays.isAnyPresented)
            }
        }

        @Test func aSecondToggleWhileOpeningCancelsTheNoteInfo() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", "# Acme\n", in: root, modified: Self.past)
                let gated = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gated)
                try await fixture.session.open(try NotePath("acme.md"))
                let overlays = PanelOverlays(
                    session: fixture.session,
                    switcher: SwitcherModel(session: fixture.session),
                    noteInfo: NoteInfoModel(session: fixture.session)
                )
                gated.holdNext(.reading)
                let opening = Task { await overlays.toggleNoteInfo() }
                await gated.waitUntilHeld()

                await overlays.toggleNoteInfo()
                gated.release()
                await opening.value

                #expect(!overlays.isAnyPresented)
            }
        }

        @Test func noteInfoWithoutANoteLeavesTheSwitcherOpen() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", "# Acme\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                let session = EditorSession(clock: fixture.clock, uiState: fixture.uiState)
                let switcher = SwitcherModel(session: session)
                switcher.setNotesStore(fixture.store)
                let overlays = PanelOverlays(
                    session: session,
                    switcher: switcher,
                    noteInfo: NoteInfoModel(session: session)
                )
                await overlays.toggleSwitcher()

                await overlays.toggleNoteInfo()

                #expect(overlays.switcher.isPresented)
                #expect(!overlays.noteInfo.isPresented)
            }
        }
    }
#endif
