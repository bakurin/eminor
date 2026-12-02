#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionModeTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let linkText = "# A\n[b](b.md)\n"

        private func fixture(in root: URL, openNotesIn: NoteOpenMode = .preview) async throws -> SessionFixture {
            try writeNoteFile("a.md", "# A\nbody\n", in: root, modified: Self.past)
            try writeNoteFile("b.md", "# B\nbody\n", in: root, modified: Self.past)
            try writeNoteFile("empty.md", "", in: root, modified: Self.past)
            try writeNoteFile("blank.md", " \n\n", in: root, modified: Self.past)
            let result = await SessionFixture(root: root)
            result.session.openNotesIn = openNotesIn
            return result
        }

        private func modes(of session: EditorSession) -> ModeLog {
            let log = ModeLog()
            session.onReload = { log.reloads.append($0.mode) }
            session.onModeChange = { log.changes.append($0) }
            return log
        }

        @MainActor
        final class ModeLog {
            var reloads: [NoteOpenMode] = []
            var changes: [NoteOpenMode] = []
        }

        @Test(arguments: [NoteOpenMode.preview, .edit])
        func anExistingNoteWithTextOpensInTheSetting(_ setting: NoteOpenMode) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root, openNotesIn: setting)
                let log = modes(of: fixture.session)

                try await fixture.session.open(try NotePath("a.md"))

                #expect(log.reloads == [setting])
                #expect(fixture.session.mode == setting)
            }
        }

        @Test(arguments: ["empty.md", "blank.md"])
        func aNoteWithAnEmptyOrWhitespaceBodyOpensInEdit(_ name: String) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                let log = modes(of: fixture.session)

                try await fixture.session.open(try NotePath(name))

                #expect(log.reloads == [.edit])
            }
        }

        @Test func openingByRefAndByLinkApplyTheSetting() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", Self.linkText, in: root, modified: Self.past)
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                let log = modes(of: fixture.session)

                _ = try await fixture.session.open(ref: "a")
                #expect(await fixture.session.openLink("b.md") == .opened)

                #expect(log.reloads == [.preview, .preview])
            }
        }

        @Test func aRequestedModeOverridesTheSettingAndTheEmptyBodyRule() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                let log = modes(of: fixture.session)

                _ = try await fixture.session.open(ref: "a", mode: .edit)
                _ = try await fixture.session.open(ref: "empty", mode: .preview)

                #expect(log.reloads == [.edit, .preview])
            }
        }

        @Test func aNewNoteAndACreatedNoteOpenInEdit() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                let log = modes(of: fixture.session)

                try await fixture.session.newNote()
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.createNote(title: "Plan", tags: [])

                #expect(log.reloads == [.edit, .preview, .edit])
            }
        }

        @Test func theEmptyNoteAfterTrashOpensInEdit() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                let log = modes(of: fixture.session)

                #expect(await fixture.session.trashCurrent())

                #expect(log.reloads == [.edit])
            }
        }

        @Test func aNewNoteWithAHeadingBodyStaysInEditWhenItsFileIsCreated() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.newNote()
                let log = modes(of: fixture.session)

                fixture.session.edit("# Title\n", revision: fixture.session.reloadRevision)
                _ = await fixture.session.saveNow()
                await fixture.session.panelDidShow()

                #expect(fixture.session.mode == .edit)
                #expect(log.changes.isEmpty)
            }
        }

        @Test(arguments: [NoteOpenMode.preview, .edit])
        func launchShowsTheRememberedNoteInTheConfiguredMode(_ setting: NoteOpenMode) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\nbody\n", in: root, modified: Self.past)
                let uiState = InMemoryUIState()
                uiState.setLastNote("path:a.md", forFolder: "notes")
                let session = EditorSession(clock: ManualClock(), uiState: uiState)
                session.openNotesIn = setting
                let log = modes(of: session)

                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                #expect(log.reloads.last == setting)
                #expect(session.mode == setting)
            }
        }

        @Test func aFolderChangeAppliesTheRulesAgain() async throws {
            try await withTemporaryRoot { first in
                try await withTemporaryRoot { second in
                    try writeNoteFile("a.md", "# A\nbody\n", in: first, modified: Self.past)
                    try writeNoteFile("c.md", "# C\nbody\n", in: second, modified: Self.past)
                    let uiState = InMemoryUIState()
                    uiState.setLastNote("path:a.md", forFolder: "first")
                    uiState.setLastNote("path:c.md", forFolder: "second")
                    let session = EditorSession(clock: ManualClock(), uiState: uiState)
                    await session.setNotesFolder(makeStore(root: first), folderKey: "first")
                    session.toggleMode()
                    #expect(session.mode == .edit)

                    await session.setNotesFolder(makeStore(root: second), folderKey: "second")

                    #expect(session.mode == .preview)
                }
            }
        }

        @Test func openingTheShownNoteWithoutAModeAndReloadingKeepTheMode() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.toggleMode()
                let log = modes(of: fixture.session)

                try await fixture.session.open(try NotePath("a.md"))
                _ = try await fixture.session.open(ref: "a")
                try writeNoteFile("a.md", "# A\nchanged\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                await fixture.session.panelDidShow()

                #expect(fixture.session.mode == .edit)
                #expect(log.changes.isEmpty)
                #expect(log.reloads == [.edit])
            }
        }

        @Test func aRequestedModeForTheShownNoteChangesTheModeWithoutAReload() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                let log = modes(of: fixture.session)

                _ = try await fixture.session.open(ref: "a", mode: .edit)
                _ = try await fixture.session.open(ref: "a", mode: .edit)
                _ = try await fixture.session.open(ref: "a", mode: .preview)

                #expect(log.changes == [.edit, .preview])
                #expect(log.reloads.isEmpty)
            }
        }

        @Test func toggleModeFlipsTheModeWithoutAReloadOrASave() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                let revision = fixture.session.reloadRevision
                let log = modes(of: fixture.session)

                fixture.session.toggleMode()
                fixture.session.toggleMode()

                #expect(log.changes == [.edit, .preview])
                #expect(log.reloads.isEmpty)
                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
            }
        }

        @Test func savingUnsavedTextInPreviewKeepsTheTextAndTheMode() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root, openNotesIn: .edit)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                fixture.session.toggleMode()
                let log = modes(of: fixture.session)

                #expect(await fixture.session.saveNow())

                #expect(fixture.session.mode == .preview)
                #expect(log.reloads.isEmpty)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: false))
                #expect(try readNoteFile("a.md", in: root).contains("unsaved"))
            }
        }

        @Test func aNoteDeletedElsewhereKeepsItsModeInPreview() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                let log = modes(of: fixture.session)

                try FileManager.default.removeItem(at: root.appendingPathComponent("a.md"))
                await fixture.session.panelDidShow()

                #expect(fixture.session.mode == .preview)
                #expect(log.changes.isEmpty)
            }
        }

        @Test func anExternalChangeToAnEditedNoteInPreviewKeepsTheMode() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root, openNotesIn: .edit)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nmine\n", revision: fixture.session.reloadRevision)
                fixture.session.toggleMode()
                let log = modes(of: fixture.session)

                try writeNoteFile("a.md", "# A\ntheirs\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                await fixture.session.panelDidShow()

                #expect(fixture.session.mode == .preview)
                #expect(log.reloads.allSatisfy { $0 == .preview })
            }
        }

        @Test func requestedModeAppliesWhenTheShownNoteWasDeletedElsewhere() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))

                try FileManager.default.removeItem(at: root.appendingPathComponent("a.md"))
                try writeNoteFile("a.md", "# A\nagain\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                _ = try await fixture.session.open(ref: "a", mode: .edit)

                #expect(fixture.session.mode == .edit)
            }
        }

        @Test func toggleModeDoesNothingWithoutANote() async throws {
            let loading = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let loadingLog = modes(of: loading)
            loading.toggleMode()
            #expect(loadingLog.changes.isEmpty)
            #expect(loading.mode == .edit)

            await loading.setNotesFolder(nil, folderKey: "none")
            loading.toggleMode()
            #expect(loadingLog.changes.isEmpty)

            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 100), in: root, modified: Self.past)
                try Data([0xFF, 0xFE, 0x80]).write(to: root.appendingPathComponent("bad.md"))
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 50)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")
                let log = modes(of: session)

                try await session.open(try NotePath("big.md"))
                session.toggleMode()
                try await session.open(try NotePath("bad.md"))
                session.toggleMode()

                #expect(log.changes.isEmpty)
                #expect(session.mode == .edit)
            }
        }

        @Test func changingOpenNotesInLeavesTheShownNotesModeAlone() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                let log = modes(of: fixture.session)

                fixture.session.openNotesIn = .edit

                #expect(fixture.session.mode == .preview)
                #expect(log.changes.isEmpty)
                try await fixture.session.open(try NotePath("b.md"))
                #expect(fixture.session.mode == .edit)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aRequestedModeWhoseLeaveIsRefusedChangesNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                defer { restorePermissions(root) }
                let log = modes(of: fixture.session)

                await #expect(throws: OpenError.leave(.couldNotSave)) {
                    _ = try await fixture.session.open(ref: "b", mode: .edit)
                }

                #expect(fixture.session.mode == .preview)
                #expect(log.reloads.isEmpty)
                #expect(log.changes.isEmpty)
            }
        }
    }
#endif
