#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct SettingsControllerTests {
        @MainActor
        private struct Fixture {
            let controller: SettingsController
            let applier: FakeSettingsApplier
            let menuModel: MenuModel
            let configStore: ConfigStore
            let clock: ManualClock
            let home: URL

            init(home: URL) {
                self.home = home
                configStore = ConfigStore(homeDirectory: home)
                applier = FakeSettingsApplier()
                clock = ManualClock()
                let session = EditorSession(clock: clock, uiState: InMemoryUIState())
                menuModel = MenuModel(session: session)
                controller = SettingsController(
                    configStore: configStore,
                    homeDirectory: home,
                    clock: clock,
                    applier: applier,
                    menuModel: menuModel,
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

            func remove() throws {
                try FileManager.default.removeItem(at: configStore.fileURL)
            }
        }

        private static let defaultHotkey = Shortcut(parsing: "ctrl+opt+n")

        private func panel(
            appearance: Appearance = .system,
            textFont: TextFont = .proportional,
            codeFont: CodeFont = .monospaced,
            fontSize: Int = 14,
            hidesOnDeactivate: Bool = false,
            isAlwaysOnTop: Bool = true,
            hidesScrollBars: Bool = true,
            inactiveOpacity: Int = 100,
            openNotesIn: NoteOpenMode = .visual,
            showsFormatBar: Bool = false
        ) -> FakeSettingsApplier.Call {
            .panel(
                PanelSettings(
                    appearance: appearance,
                    textFont: textFont,
                    codeFont: codeFont,
                    fontSize: fontSize,
                    hidesOnDeactivate: hidesOnDeactivate,
                    isAlwaysOnTop: isAlwaysOnTop,
                    hidesScrollBars: hidesScrollBars,
                    inactiveOpacity: inactiveOpacity,
                    openNotesIn: openNotesIn,
                    showsFormatBar: showsFormatBar
                )
            )
        }

        // MARK: Launch

        @Test func launchAppliesEveryKeyOnce() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write(
                    """
                    {"version": 1, "notesDir": "~/Notes", "hotkey": "cmd+opt+k", "appearance": "dark",
                     "fontSize": 20, "hideOnDeactivate": true, "textFont": "monospaced", "codeFont": "Menlo", "openNotesIn": "edit"}
                    """
                )
                await fixture.controller.reload()
                #expect(
                    fixture.applier.calls == [
                        panel(
                            appearance: .dark,
                            textFont: .monospaced,
                            codeFont: .family("Menlo"),
                            fontSize: 20,
                            hidesOnDeactivate: true,
                            openNotesIn: .markdown,
                            showsFormatBar: false
                        ),
                        .hotkey(Shortcut(parsing: "cmd+opt+k")),
                        .folder(home.appending(path: "Notes", directoryHint: .isDirectory)),
                        .folderChoice(true),
                    ]
                )
                #expect(fixture.controller.access == .editable)
                #expect(fixture.controller.settings.fontSize == 20)
            }
        }

        @Test func launchAppliesAFamilyAlreadyInTheFile() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1, \"textFont\": \"JetBrains Mono\", \"codeFont\": \"Menlo\"}")
                await fixture.controller.reload()
                #expect(fixture.controller.settings.textFont == .family("JetBrains Mono"))
                #expect(fixture.controller.settings.codeFont == .family("Menlo"))
                #expect(
                    fixture.applier.calls.contains(
                        panel(textFont: .family("JetBrains Mono"), codeFont: .family("Menlo"))
                    )
                )
            }
        }

        @Test func launchWithoutNotesDirClosesTheFolder() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls.contains(.folder(nil)))
            }
        }

        @Test func aMissingFileAppliesTheDefaults() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                await fixture.controller.reload()
                #expect(
                    fixture.applier.calls == [
                        panel(),
                        .hotkey(Self.defaultHotkey),
                        .folder(nil),
                        .folderChoice(true),
                    ]
                )
                #expect(fixture.controller.access == .editable)
            }
        }

        @Test(arguments: [
            ("{not json", ConfigProblem.invalid),
            ("[1, 2]", ConfigProblem.invalid),
        ])
        func launchWithAnInvalidFileAppliesTheDefaultsOnce(text: String, problem: ConfigProblem) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write(text)
                await fixture.controller.reload()
                #expect(
                    fixture.applier.calls == [
                        panel(),
                        .hotkey(Self.defaultHotkey),
                        .folder(nil),
                        .folderChoice(false),
                    ]
                )
                #expect(fixture.controller.access == .unusable(problem))
                #expect(fixture.menuModel.warnings == [.configInvalid])
                #expect(fixture.menuModel.hotkey == Self.defaultHotkey)
            }
        }

        @Test func launchWithAnUnreadablePathAppliesTheDefaultsOnce() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try FileManager.default.createDirectory(
                    at: fixture.configStore.fileURL,
                    withIntermediateDirectories: true
                )
                await fixture.controller.reload()
                #expect(
                    fixture.applier.calls == [
                        panel(),
                        .hotkey(Self.defaultHotkey),
                        .folder(nil),
                        .folderChoice(false),
                    ]
                )
                #expect(fixture.controller.access == .unusable(.unreadable))
            }
        }

        @Test func anInvalidValueInOneKeyUsesItsDefaultAndTheOtherKeysApply() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"fontSize\": \"big\", \"appearance\": \"dark\"}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls.contains(panel(appearance: .dark)))
                #expect(fixture.controller.access == .editable)
                #expect(fixture.menuModel.warnings == [.settings(.invalidValue(.fontSize))])
            }
        }

        @Test func aDanglingConfigLinkAppliesTheDefaultsAndStaysEditable() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try FileManager.default.createDirectory(
                    at: fixture.configStore.fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.createSymbolicLink(
                    at: fixture.configStore.fileURL,
                    withDestinationURL: home.appending(path: "dotfiles/missing.json")
                )
                await fixture.controller.reload()
                #expect(fixture.applier.calls.contains(.folder(nil)))
                #expect(fixture.controller.access == .editable)
                await #expect(throws: SettingsChangeError.notSaved) {
                    try await fixture.controller.setFontSize(20)
                }
                #expect(fixture.controller.settings.fontSize == 14)
            }
        }

        @Test func aNewerVersionIsReadOnlyWithItsValuesApplied() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 99, \"fontSize\": 18}")
                await fixture.controller.reload()
                #expect(fixture.controller.access == .readOnly)
                #expect(fixture.applier.calls.contains(panel(fontSize: 18)))
                #expect(fixture.applier.calls.last == .folderChoice(false))
                #expect(fixture.menuModel.warnings == [.settings(.newerVersion)])
            }
        }

        // MARK: Later reloads

        @Test func aLaterInvalidReloadAppliesNothingAndKeepsTheLastValidSettings() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1, \"fontSize\": 20}")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{broken")
                await fixture.controller.reload()
                #expect(fixture.applier.calls == [.folderChoice(false)])
                #expect(fixture.controller.settings.fontSize == 20)
                #expect(fixture.controller.access == .unusable(.invalid))
                #expect(fixture.menuModel.warnings == [.configInvalid])
            }
        }

        @Test func backToValidAppliesOnlyWhatDiffersFromTheLastValidFile() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1, \"fontSize\": 20}")
                await fixture.controller.reload()
                try fixture.write("{broken")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \"fontSize\": 20, \"appearance\": \"light\"}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls == [panel(appearance: .light, fontSize: 20), .folderChoice(true)])
                #expect(fixture.controller.access == .editable)
                #expect(fixture.menuModel.warnings.isEmpty)
            }
        }

        @Test func backToTheSameValidFileAppliesNothing() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1, \"fontSize\": 20}")
                await fixture.controller.reload()
                try fixture.write("{broken")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \"fontSize\": 20}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls == [.folderChoice(true)])
            }
        }

        @Test func anUnchangedReloadCallsNothing() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1, \"fontSize\": 20}")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()
                await fixture.controller.reload()
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test(arguments: [
            (
                "\"appearance\": \"dark\"",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .dark,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"fontSize\": 22",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 22,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"hideOnDeactivate\": true",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: true,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"alwaysOnTop\": false",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: false,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"hideScrollBars\": false",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: false,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"inactiveOpacity\": 60",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 60,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"openNotesIn\": \"edit\"",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .markdown,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"formatBar\": true",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: true
                    )
                )
            ),
            (
                "\"textFont\": \"monospaced\"",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .monospaced,
                        codeFont: .monospaced,
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
            (
                "\"codeFont\": \"Menlo\"",
                FakeSettingsApplier.Call.panel(
                    PanelSettings(
                        appearance: .system,
                        textFont: .proportional,
                        codeFont: .family("Menlo"),
                        fontSize: 14,
                        hidesOnDeactivate: false,
                        isAlwaysOnTop: true,
                        hidesScrollBars: true,
                        inactiveOpacity: 100,
                        openNotesIn: .visual,
                        showsFormatBar: false
                    )
                )
            ),
        ])
        func aChangeOfOnePanelValueCallsApplyPanelSettingsOnce(entry: String, expected: FakeSettingsApplier.Call)
            async throws
        {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \(entry)}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls == [expected])
            }
        }

        @Test func aChangeOfOnlyALeftoverEditorFontAppliesNothing() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \"editorFont\": \"JetBrains Mono\"}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test func aHotkeyChangeRegistersOnce() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \"hotkey\": \"cmd+opt+k\"}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls == [.hotkey(Shortcut(parsing: "cmd+opt+k"))])
                #expect(fixture.menuModel.hotkey == Shortcut(parsing: "cmd+opt+k"))
            }
        }

        @Test func aNotesDirChangeSwitchesTheFolder() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \"notesDir\": \"~/Other\"}")
                await fixture.controller.reload()
                #expect(fixture.applier.calls == [.folder(home.appending(path: "Other", directoryHint: .isDirectory))])
            }
        }

        // MARK: Change stream

        @Test func changesWithinTheDebounceCoalesceIntoOneReload() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
                await fixture.controller.start(changes: changes)
                _ = fixture.applier.takeCalls()

                try fixture.write("{\"version\": 1, \"fontSize\": 18}")
                continuation.yield()
                await waitUntil { fixture.controller.receivedChangeCount == 1 }
                fixture.clock.advance(by: .milliseconds(100))

                try fixture.write("{\"version\": 1, \"fontSize\": 24}")
                continuation.yield()
                await waitUntil { fixture.controller.receivedChangeCount == 2 }
                fixture.clock.advance(by: .milliseconds(150))
                await fixture.controller.waitUntilIdle()
                #expect(fixture.applier.calls.isEmpty)

                fixture.clock.advance(by: .milliseconds(100))
                await waitUntil { !fixture.applier.calls.isEmpty }
                await fixture.controller.waitUntilIdle()
                #expect(fixture.applier.calls == [panel(fontSize: 24)])
                fixture.controller.stop()
                continuation.finish()
            }
        }

        @Test func aFileMissingThenPresentAgainWithinTheDebounceAppliesNothing() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                let text = "{\"version\": 1, \"fontSize\": 20}"
                try fixture.write(text)
                let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
                await fixture.controller.start(changes: changes)
                _ = fixture.applier.takeCalls()

                try fixture.remove()
                continuation.yield()
                await waitUntil { fixture.controller.receivedChangeCount == 1 }
                try fixture.write(text)
                continuation.yield()
                await waitUntil { fixture.controller.receivedChangeCount == 2 }
                fixture.clock.advance(by: .milliseconds(250))
                await fixture.controller.waitUntilIdle()
                // The reload has run once the idle wait returns only if it was enqueued, so give it a turn
                await Task.yield()
                await fixture.controller.waitUntilIdle()
                #expect(fixture.applier.calls.isEmpty)
                #expect(fixture.controller.settings.fontSize == 20)
                fixture.controller.stop()
                continuation.finish()
            }
        }

        @Test func aTruncatedFileWrittenAgainWithinTheDebounceAppliesOnlyTheFinalValue() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{\"version\": 1}")
                let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
                await fixture.controller.start(changes: changes)
                _ = fixture.applier.takeCalls()

                try fixture.write("")
                continuation.yield()
                await waitUntil { fixture.controller.receivedChangeCount == 1 }
                try fixture.write("{\"version\": 1, \"appearance\": \"dark\"}")
                continuation.yield()
                await waitUntil { fixture.controller.receivedChangeCount == 2 }
                fixture.clock.advance(by: .milliseconds(250))
                await waitUntil { !fixture.applier.calls.isEmpty }
                await fixture.controller.waitUntilIdle()
                #expect(fixture.applier.calls == [panel(appearance: .dark)])
                #expect(fixture.controller.access == .editable)
                fixture.controller.stop()
                continuation.finish()
            }
        }
    }
#endif
