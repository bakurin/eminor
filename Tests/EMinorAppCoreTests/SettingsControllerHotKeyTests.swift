#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct SettingsControllerHotKeyTests {
        @MainActor
        private struct Fixture {
            let controller: SettingsController
            let applier = FakeSettingsApplier()
            let configStore: ConfigStore
            let home: URL

            init(home: URL) {
                self.home = home
                configStore = ConfigStore(homeDirectory: home)
                let clock = ManualClock()
                let session = EditorSession(clock: clock, uiState: InMemoryUIState())
                controller = SettingsController(
                    configStore: configStore,
                    homeDirectory: home,
                    clock: clock,
                    applier: applier,
                    menuModel: MenuModel(session: session),
                    session: session
                )
            }

            var configDirectory: URL {
                configStore.fileURL.deletingLastPathComponent()
            }

            func write(_ text: String) throws {
                try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
                try Data(text.utf8).write(to: configStore.fileURL)
            }

            func text() throws -> String {
                String(decoding: try Data(contentsOf: configStore.fileURL), as: UTF8.self)
            }

            // A reload of the given file, with the applier's calls forgotten
            func launch(with text: String) async throws {
                try write(text)
                await controller.reload()
                _ = applier.takeCalls()
            }
        }

        private func shortcut(_ text: String) throws -> Shortcut {
            try #require(Shortcut(parsing: text))
        }

        // MARK: Writes

        @Test func aNewShortcutIsStoredCanonicallyAndRegisteredOnce() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                let new = try shortcut("opt+ctrl+m")
                try await fixture.controller.setHotKey(new)
                #expect(fixture.applier.takeCalls() == [.hotkey(new)])
                #expect(try fixture.text().contains("\"hotkey\" : \"ctrl+opt+m\""))
                #expect(fixture.controller.settings.hotkey == new)

                await fixture.controller.reload()
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test func clearingTheShortcutStoresAnEmptyString() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try await fixture.controller.setHotKey(nil)
                #expect(fixture.applier.takeCalls() == [.hotkey(nil)])
                #expect(try fixture.text().contains("\"hotkey\" : \"\""))
                #expect(fixture.controller.settings.hotkey == nil)
            }
        }

        @Test(arguments: [
            (MenuModel.HotKeyProblem.unavailable, HotKeyChangeError.unavailable),
            (MenuModel.HotKeyProblem.optionOnly, HotKeyChangeError.optionOnly),
        ])
        func aRefusedShortcutRestoresThePreviousOneAndWritesNothing(
            problem: MenuModel.HotKeyProblem,
            expected: HotKeyChangeError
        ) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                let previous = try shortcut("ctrl+opt+k")
                let attempted = try shortcut("opt+n")
                fixture.applier.hotkeyProblems = [problem]
                await #expect(throws: expected) {
                    try await fixture.controller.setHotKey(attempted)
                }
                #expect(fixture.applier.takeCalls() == [.hotkey(attempted), .hotkey(previous)])
                #expect(try fixture.text() == "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                #expect(fixture.controller.settings.hotkey == previous)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aWriteFailureRestoresThePreviousShortcut() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                let previous = try shortcut("ctrl+opt+k")
                let attempted = try shortcut("ctrl+opt+m")
                try makeReadOnly(fixture.configDirectory)
                defer { restorePermissions(fixture.configDirectory) }
                await #expect(throws: HotKeyChangeError.notSaved) {
                    try await fixture.controller.setHotKey(attempted)
                }
                #expect(fixture.applier.takeCalls() == [.hotkey(attempted), .hotkey(previous)])
                #expect(fixture.controller.settings.hotkey == previous)
            }
        }

        @Test(arguments: ["{broken", "{\"version\": 99}"])
        func aFileThatCannotBeEditedIsRefused(text: String) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: text)
                await #expect(throws: HotKeyChangeError.notEditable) {
                    try await fixture.controller.setHotKey(try shortcut("ctrl+opt+m"))
                }
                #expect(fixture.applier.calls.isEmpty)
                #expect(try fixture.text() == text)
            }
        }

        // MARK: Recording

        @Test func recordingSuspendsTheShortcutAndEndingRestoresIt() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                fixture.controller.beginRecordingShortcut()
                #expect(fixture.controller.isRecordingShortcut)
                #expect(fixture.applier.takeCalls() == [.hotkey(nil)])
                fixture.controller.endRecordingShortcut()
                #expect(!fixture.controller.isRecordingShortcut)
                #expect(fixture.applier.takeCalls() == [.hotkey(try shortcut("ctrl+opt+k"))])
            }
        }

        @Test func beginAndEndAreIdempotent() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                fixture.controller.endRecordingShortcut()
                #expect(fixture.applier.calls.isEmpty)
                fixture.controller.beginRecordingShortcut()
                fixture.controller.beginRecordingShortcut()
                #expect(fixture.applier.takeCalls() == [.hotkey(nil)])
                fixture.controller.endRecordingShortcut()
                fixture.controller.endRecordingShortcut()
                #expect(fixture.applier.takeCalls() == [.hotkey(try shortcut("ctrl+opt+k"))])
            }
        }

        @Test func aFileChangeDuringRecordingIsRegisteredWhenRecordingEnds() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                fixture.controller.beginRecordingShortcut()
                _ = fixture.applier.takeCalls()
                try fixture.write("{\"version\": 1, \"hotkey\": \"ctrl+opt+j\"}")
                await fixture.controller.reload()
                #expect(fixture.applier.takeCalls().isEmpty)
                fixture.controller.endRecordingShortcut()
                #expect(fixture.applier.takeCalls() == [.hotkey(try shortcut("ctrl+opt+j"))])
            }
        }

        @Test func settingAShortcutEndsRecording() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"hotkey\": \"ctrl+opt+k\"}")
                fixture.controller.beginRecordingShortcut()
                _ = fixture.applier.takeCalls()
                let new = try shortcut("ctrl+opt+m")
                try await fixture.controller.setHotKey(new)
                #expect(!fixture.controller.isRecordingShortcut)
                #expect(fixture.applier.takeCalls() == [.hotkey(new)])
                fixture.controller.endRecordingShortcut()
                #expect(fixture.applier.calls.isEmpty)
            }
        }
    }
#endif
