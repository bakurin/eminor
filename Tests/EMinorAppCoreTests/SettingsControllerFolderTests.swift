#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct SettingsControllerFolderTests {
        @MainActor
        private struct Fixture {
            let controller: SettingsController
            let applier: FakeSettingsApplier
            let session: EditorSession
            let configStore: ConfigStore
            let clock: ManualClock
            let home: URL

            init(home: URL) {
                self.home = home
                configStore = ConfigStore(homeDirectory: home)
                applier = FakeSettingsApplier()
                clock = ManualClock()
                session = EditorSession(clock: clock, uiState: InMemoryUIState())
                controller = SettingsController(
                    configStore: configStore,
                    homeDirectory: home,
                    clock: clock,
                    applier: applier,
                    menuModel: MenuModel(session: session),
                    session: session
                )
            }

            func write(_ text: String) throws {
                try FileManager.default.createDirectory(
                    at: configStore.fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data(text.utf8).write(to: configStore.fileURL)
            }

            func writeConfig(notesDir: String?, hotkey: String = "ctrl+opt+n") throws {
                let notes = notesDir.map { ", \"notesDir\": \"\($0)\"" } ?? ""
                try write("{\"version\": 1, \"hotkey\": \"\(hotkey)\"\(notes)}")
            }

            func folderCalls() -> [URL?] {
                applier.takeCalls().compactMap { call in
                    if case .folder(let url) = call {
                        return .some(url)
                    }
                    return nil
                }
            }

            func notesSaved() async {
                session.onNoteSaved?()
                await controller.waitUntilIdle()
            }
        }

        private func folder(_ name: String, in home: URL) -> URL {
            home.appending(path: name, directoryHint: .isDirectory)
        }

        // MARK: Scripted

        @Test func aSwitchedFolderClearsTheNotice() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                fixture.applier.folderResults = [.refused, .switched]
                await fixture.controller.reload()
                #expect(fixture.controller.folderNotice == .switchPending(folder("A", in: home)))

                try fixture.writeConfig(notesDir: "~/B")
                await fixture.controller.reload()

                #expect(fixture.controller.folderNotice == nil)
            }
        }

        @Test func aRefusedSwitchIsPendingAndRetriedAfterTheNextSave() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                fixture.applier.folderResults = [.refused, .switched]
                await fixture.controller.reload()
                #expect(fixture.controller.folderNotice == .switchPending(folder("A", in: home)))
                _ = fixture.applier.takeCalls()

                await fixture.notesSaved()

                #expect(fixture.applier.takeCalls() == [.folder(folder("A", in: home))])
                #expect(fixture.controller.folderNotice == nil)

                await fixture.notesSaved()
                #expect(fixture.applier.takeCalls().isEmpty)
            }
        }

        @Test func aRefusedRetryStaysPending() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                fixture.applier.folderResults = [.refused, .refused, .switched]
                await fixture.controller.reload()

                await fixture.notesSaved()
                #expect(fixture.controller.folderNotice == .switchPending(folder("A", in: home)))

                await fixture.notesSaved()
                #expect(fixture.controller.folderNotice == nil)
            }
        }

        @Test func anUnusableFolderSetsTheNoticeAndIsNotRetriedOnSave() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                fixture.applier.folderResults = [.unusable]
                await fixture.controller.reload()
                #expect(fixture.controller.folderNotice == .unusable(folder("A", in: home)))
                _ = fixture.applier.takeCalls()

                await fixture.notesSaved()

                #expect(fixture.folderCalls().isEmpty)
                #expect(fixture.controller.folderNotice == .unusable(folder("A", in: home)))
            }
        }

        @Test func revertingToTheFolderInUseClearsAPendingSwitch() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                await fixture.controller.reload()
                try fixture.writeConfig(notesDir: "~/B")
                fixture.applier.folderResults = [.refused]
                await fixture.controller.reload()
                #expect(fixture.controller.folderNotice == .switchPending(folder("B", in: home)))
                _ = fixture.applier.takeCalls()

                try fixture.writeConfig(notesDir: "~/A")
                await fixture.controller.reload()

                #expect(fixture.controller.folderNotice == nil)
                #expect(fixture.folderCalls().isEmpty)
                await fixture.notesSaved()
                #expect(fixture.folderCalls().isEmpty)
            }
        }

        @Test func aReloadThatChangesAnotherKeyLeavesAPendingSwitchAlone() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                fixture.applier.folderResults = [.refused]
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.writeConfig(notesDir: "~/A", hotkey: "cmd+opt+k")
                await fixture.controller.reload()

                #expect(fixture.folderCalls().isEmpty)
                #expect(fixture.controller.folderNotice == .switchPending(folder("A", in: home)))
            }
        }

        @Test func removingNotesDirSwitchesToNoFolder() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.writeConfig(notesDir: nil)
                await fixture.controller.reload()

                #expect(fixture.folderCalls() == [nil])
                #expect(fixture.controller.folderNotice == nil)
            }
        }

        @Test func aRefusedRemovalStaysPendingAndIsRetriedOnSave() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                await fixture.controller.reload()
                try fixture.writeConfig(notesDir: nil)
                fixture.applier.folderResults = [.refused, .switched]
                await fixture.controller.reload()
                #expect(fixture.controller.folderNotice == .switchPending(nil))
                _ = fixture.applier.takeCalls()

                await fixture.notesSaved()

                #expect(fixture.folderCalls() == [nil])
                #expect(fixture.controller.folderNotice == nil)
            }
        }

        // MARK: Choosing

        private func notesDir(_ fixture: Fixture) throws -> JSONValue? {
            try fixture.configStore.load()?.values["notesDir"]
        }

        @Test func choosingSwitchesThenWritesAndTheNextReloadDoesNotSwitchAgain() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: nil)
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                let result = await fixture.controller.chooseNotesFolder(folder("A", in: home))

                #expect(result == .switched)
                #expect(try notesDir(fixture) == .string("~/A"))
                #expect(fixture.folderCalls() == [folder("A", in: home)])
                await fixture.controller.reload()
                #expect(fixture.folderCalls().isEmpty)
                #expect(fixture.controller.settings.notesDirectory == folder("A", in: home))
            }
        }

        @Test(arguments: [FolderSwitch.refused, .unusable])
        func aRefusedOrUnusableChoiceWritesNothing(_ outcome: FolderSwitch) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                await fixture.controller.reload()
                let bytes = try Data(contentsOf: fixture.configStore.fileURL)
                fixture.applier.folderResults = [outcome]

                let result = await fixture.controller.chooseNotesFolder(folder("B", in: home))

                #expect(result == (outcome == .refused ? .refused : .unusable))
                #expect(try Data(contentsOf: fixture.configStore.fileURL) == bytes)
            }
        }

        @Test(arguments: ["{not json", #"{"version": 99}"#])
        func choosingOnANonEditableFileDoesNotSwitch(_ content: String) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write(content)
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                let result = await fixture.controller.chooseNotesFolder(folder("A", in: home))

                #expect(result == .notEditable)
                #expect(fixture.folderCalls().isEmpty)
                #expect(try Data(contentsOf: fixture.configStore.fileURL) == Data(content.utf8))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedWriteAfterTheSwitchNeitherSwitchesBackOnReloadNorOnSave() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.writeConfig(notesDir: "~/A")
                fixture.applier.folderResults = [.refused]
                await fixture.controller.reload()
                #expect(fixture.controller.folderNotice == .switchPending(folder("A", in: home)))
                _ = fixture.applier.takeCalls()
                let configDirectory = fixture.configStore.fileURL.deletingLastPathComponent()
                try makeReadOnly(configDirectory)
                defer { restorePermissions(configDirectory) }

                let result = await fixture.controller.chooseNotesFolder(folder("B", in: home))

                #expect(result == .switchedButNotSaved(.writeFailed(fixture.configStore.fileURL)))
                #expect(fixture.controller.folderNotice == nil)
                _ = fixture.applier.takeCalls()
                await fixture.controller.reload()
                await fixture.notesSaved()
                #expect(fixture.folderCalls().isEmpty)
            }
        }

        // MARK: Real session

        @Suite(.serialized)
        @MainActor
        struct RealSession {
            private func folder(_ name: String, in home: URL) -> URL {
                home.appending(path: name, directoryHint: .isDirectory)
            }

            @Test(.enabled(if: getuid() != 0))
            func aSwitchRefusedBecauseTheNoteCannotBeSavedHappensAfterTheNextSave() async throws {
                try await withTemporaryRoot { home in
                    let fixture = Fixture(home: home)
                    let oldFolder = folder("old", in: home)
                    let newFolder = folder("new", in: home)
                    try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
                    try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: true)
                    try writeNoteFile("a.md", "# A\n", in: oldFolder, modified: Date(timeIntervalSince1970: 1_000))
                    try writeNoteFile("n.md", "# N\n", in: newFolder, modified: Date(timeIntervalSince1970: 1_000))
                    fixture.applier.forwardingSession = fixture.session
                    try fixture.writeConfig(notesDir: "~/old")
                    await fixture.controller.reload()
                    try await fixture.session.openExisting(try NotePath("a.md"))
                    fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                    try makeReadOnly(oldFolder)
                    defer { restorePermissions(oldFolder) }
                    try fixture.writeConfig(notesDir: "~/new")
                    let configBytes = try Data(contentsOf: fixture.configStore.fileURL)

                    await fixture.controller.reload()

                    #expect(fixture.controller.folderNotice == .switchPending(newFolder))
                    #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))

                    restorePermissions(oldFolder)
                    fixture.session.edit("# A\nunsaved again\n", revision: fixture.session.reloadRevision)
                    #expect(await fixture.session.saveNow())
                    await fixture.controller.waitUntilIdle()

                    #expect(fixture.controller.folderNotice == nil)
                    #expect(fixture.session.content == .note(text: "", isDirty: false))
                    #expect(try readNoteFile("a.md", in: oldFolder).hasSuffix("# A\nunsaved again\n"))
                    #expect(try Data(contentsOf: fixture.configStore.fileURL) == configBytes)
                    #expect(fixture.applier.takeCalls().filter { $0 == .folder(newFolder) }.count == 2)
                }
            }

            @Test func theSaveMadeWhileLeavingTheNoteDuringASwitchDoesNotStartASecondSwitch() async throws {
                try await withTemporaryRoot { home in
                    let fixture = Fixture(home: home)
                    let oldFolder = folder("old", in: home)
                    let newFolder = folder("new", in: home)
                    try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
                    try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: true)
                    try writeNoteFile("a.md", "# A\n", in: oldFolder, modified: Date(timeIntervalSince1970: 1_000))
                    fixture.applier.forwardingSession = fixture.session
                    try fixture.writeConfig(notesDir: "~/old")
                    await fixture.controller.reload()
                    try await fixture.session.openExisting(try NotePath("a.md"))
                    fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                    _ = fixture.applier.takeCalls()

                    try fixture.writeConfig(notesDir: "~/new")
                    await fixture.controller.reload()
                    await fixture.controller.waitUntilIdle()

                    let switches = fixture.applier.takeCalls().filter { $0 == .folder(newFolder) }
                    #expect(switches.count == 1)
                    #expect(fixture.controller.folderNotice == nil)
                    #expect(try readNoteFile("a.md", in: oldFolder).hasSuffix("# A\nunsaved\n"))
                }
            }

            @Test func launchWithoutNotesDirEndsWithNoFolder() async throws {
                try await withTemporaryRoot { home in
                    let fixture = Fixture(home: home)
                    fixture.applier.forwardingSession = fixture.session
                    try fixture.writeConfig(notesDir: nil)

                    await fixture.controller.reload()

                    #expect(fixture.session.content == .noFolder)
                    #expect(fixture.controller.folderNotice == nil)
                }
            }
        }
    }
#endif
