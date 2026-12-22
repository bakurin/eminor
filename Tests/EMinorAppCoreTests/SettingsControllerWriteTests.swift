#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct SettingsControllerWriteTests {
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

            func contents() throws -> Data {
                try Data(contentsOf: configStore.fileURL)
            }

            // A reload of the given file, with the applier's calls forgotten
            func launch(with text: String) async throws {
                try write(text)
                await controller.reload()
                _ = applier.takeCalls()
            }
        }

        private enum Setter: CaseIterable, CustomTestStringConvertible {
            case appearance, textFont, codeFont, fontSize, hidesOnDeactivate, alwaysOnTop, hidesScrollBars,
                inactiveOpacity,
                openNotesIn, showsFormatBar

            var testDescription: String { String(describing: self) }

            func run(_ controller: SettingsController) async throws(SettingsChangeError) {
                switch self {
                case .appearance:
                    try await controller.setAppearance(.dark)
                case .textFont:
                    try await controller.setTextFont(.monospaced)
                case .codeFont:
                    try await controller.setCodeFont(.family("Menlo"))
                case .fontSize:
                    try await controller.setFontSize(20)
                case .hidesOnDeactivate:
                    try await controller.setHidesOnDeactivate(true)
                case .alwaysOnTop:
                    try await controller.setAlwaysOnTop(false)
                case .hidesScrollBars:
                    try await controller.setHidesScrollBars(false)
                case .inactiveOpacity:
                    try await controller.setInactiveOpacity(60)
                case .openNotesIn:
                    try await controller.setOpenNotesIn(.markdown)
                case .showsFormatBar:
                    try await controller.setShowsFormatBar(true)
                }
            }

            var key: String {
                switch self {
                case .appearance: "appearance"
                case .textFont: "textFont"
                case .codeFont: "codeFont"
                case .fontSize: "fontSize"
                case .hidesOnDeactivate: "hideOnDeactivate"
                case .alwaysOnTop: "alwaysOnTop"
                case .hidesScrollBars: "hideScrollBars"
                case .inactiveOpacity: "inactiveOpacity"
                case .openNotesIn: "openNotesIn"
                case .showsFormatBar: "formatBar"
                }
            }

            var storedValue: String {
                switch self {
                case .appearance: "\"dark\""
                case .textFont: "\"monospaced\""
                case .codeFont: "\"Menlo\""
                case .fontSize: "20"
                case .hidesOnDeactivate: "true"
                case .alwaysOnTop: "false"
                case .hidesScrollBars: "false"
                case .inactiveOpacity: "60"
                case .openNotesIn: "\"markdown\""
                case .showsFormatBar: "true"
                }
            }

            var expectedPanel: PanelSettings {
                PanelSettings(
                    appearance: self == .appearance ? .dark : .system,
                    textFont: self == .textFont ? .monospaced : .proportional,
                    codeFont: self == .codeFont ? .family("Menlo") : .monospaced,
                    fontSize: self == .fontSize ? 20 : 14,
                    hidesOnDeactivate: self == .hidesOnDeactivate,
                    isAlwaysOnTop: self != .alwaysOnTop,
                    hidesScrollBars: self != .hidesScrollBars,
                    inactiveOpacity: self == .inactiveOpacity ? 60 : 100,
                    openNotesIn: self == .openNotesIn ? .markdown : .visual,
                    showsFormatBar: self == .showsFormatBar
                )
            }
        }

        // MARK: Values

        @Test
        private func familyFontsAreWrittenAndApplied() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try await fixture.controller.setTextFont(.family("JetBrains Mono"))
                try await fixture.controller.setCodeFont(.family("Menlo"))
                let written = try JSONSerialization.jsonObject(with: fixture.contents()) as? [String: Any]
                #expect(written?["textFont"] as? String == "JetBrains Mono")
                #expect(written?["codeFont"] as? String == "Menlo")
                #expect(fixture.controller.settings.textFont == .family("JetBrains Mono"))
                #expect(fixture.controller.settings.codeFont == .family("Menlo"))
                #expect(
                    fixture.applier.calls.last
                        == .panel(
                            PanelSettings(
                                appearance: .system,
                                textFont: .family("JetBrains Mono"),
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
                )
            }
        }

        @Test(arguments: [TextFont.monospaced, .proportional, .family("Menlo"), .family("Ame\u{0301}lie")])
        private func textFontIsWrittenAsItsRawValue(font: TextFont) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"textFont\": \"Courier\"}")
                try await fixture.controller.setTextFont(font)
                let written = try JSONSerialization.jsonObject(with: fixture.contents()) as? [String: Any]
                expectSameBytes(written?["textFont"] as? String ?? "", font.rawValue)
                #expect(fixture.controller.settings.textFont == font)
            }
        }

        @Test(arguments: [CodeFont.monospaced, .family("Menlo"), .family("Ame\u{0301}lie")])
        private func codeFontIsWrittenAsItsRawValue(font: CodeFont) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"codeFont\": \"Courier\"}")
                try await fixture.controller.setCodeFont(font)
                let written = try JSONSerialization.jsonObject(with: fixture.contents()) as? [String: Any]
                expectSameBytes(written?["codeFont"] as? String ?? "", font.rawValue)
                #expect(fixture.controller.settings.codeFont == font)
            }
        }

        @Test func aLeftoverEditorFontSurvivesAWriteByteForByte() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"editorFont\": \"JetBrains Mono\"}")
                try await fixture.controller.setFontSize(20)
                let expected = """
                    {
                      "editorFont" : "JetBrains Mono",
                      "fontSize" : 20,
                      "version" : 1
                    }

                    """
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), expected)
                #expect(fixture.controller.settings.textFont == UserSettings.defaultTextFont)
            }
        }

        @Test
        private func turningAlwaysOnTopBackOnWritesTrue() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"alwaysOnTop\": false}")
                try await fixture.controller.setAlwaysOnTop(true)
                let text = String(decoding: try fixture.contents(), as: UTF8.self)
                #expect(text.contains("\"alwaysOnTop\" : true"))
                #expect(fixture.controller.settings.isAlwaysOnTop)
            }
        }

        @Test(arguments: Setter.allCases)
        private func eachSetterWritesTheCanonicalValueAndAppliesItOnce(setter: Setter) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try await setter.run(fixture.controller)
                #expect(fixture.applier.calls == [.panel(setter.expectedPanel)])
                let written = try JSONSerialization.jsonObject(with: fixture.contents()) as? [String: Any]
                #expect(written?.count == 2)
                #expect(written?["version"] as? Int == 1)
                let text = String(decoding: try fixture.contents(), as: UTF8.self)
                #expect(text.contains("\"\(setter.key)\" : \(setter.storedValue)"))
                #expect(PanelSettings(fixture.controller.settings) == setter.expectedPanel)

                await fixture.controller.reload()
                #expect(fixture.applier.calls == [.panel(setter.expectedPanel)])
            }
        }

        @Test func anOldOpenNotesInNameSurvivesAWriteOfAnotherKey() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1, \"openNotesIn\": \"preview\"}")
                try await fixture.controller.setFontSize(20)
                let text = String(decoding: try fixture.contents(), as: UTF8.self)
                #expect(text.contains("\"openNotesIn\" : \"preview\""))
                #expect(fixture.controller.settings.openNotesIn == .visual)
                #expect(fixture.controller.settings.warnings.isEmpty)
            }
        }

        @Test func unknownKeysAndInvalidValuesOfOtherKeysSurviveByteForByte() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(
                    with:
                        "{\"version\": 1, \"zzz\": {\"a\": [1, 2]}, \"hotkey\": \"bogus\", \"codeFont\": \"proportional\"}"
                )
                try await fixture.controller.setAppearance(.light)
                let expected = """
                    {
                      "appearance" : "light",
                      "codeFont" : "proportional",
                      "hotkey" : "bogus",
                      "version" : 1,
                      "zzz" : {
                        "a" : [
                          1,
                          2
                        ]
                      }
                    }

                    """
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), expected)
            }
        }

        @Test func settingTheCurrentValueWritesNothing() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                let handFormatted = "{ \"version\": 1,   \"fontSize\": 20 }"
                try await fixture.launch(with: handFormatted)
                try await fixture.controller.setFontSize(20)
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), handFormatted)
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test(arguments: [9, 33, 0, -1])
        func anOutOfRangeFontSizeIsInvalid(fontSize: Int) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                await #expect(throws: SettingsChangeError.invalidValue) {
                    try await fixture.controller.setFontSize(fontSize)
                }
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), "{\"version\": 1}")
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test(arguments: [10, 19, 101, 0, -1])
        func anOutOfRangeInactiveOpacityIsInvalid(inactiveOpacity: Int) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                await #expect(throws: SettingsChangeError.invalidValue) {
                    try await fixture.controller.setInactiveOpacity(inactiveOpacity)
                }
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), "{\"version\": 1}")
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test(arguments: [20, 100])
        func theInactiveOpacityBoundsAreAccepted(inactiveOpacity: Int) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try await fixture.controller.setInactiveOpacity(inactiveOpacity)
                #expect(fixture.controller.settings.inactiveOpacity == inactiveOpacity)
            }
        }

        @Test(arguments: [10, 32])
        func theFontSizeBoundsAreAccepted(fontSize: Int) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try await fixture.controller.setFontSize(fontSize)
                #expect(fixture.controller.settings.fontSize == fontSize)
            }
        }

        // MARK: Refusals

        @Test(arguments: Setter.allCases, ["{broken", "[1]", "{\"version\": 99}"])
        private func aFileThatCannotBeEditedIsRefusedAndLeftAlone(setter: Setter, text: String) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: text)
                await #expect(throws: SettingsChangeError.notEditable) {
                    try await setter.run(fixture.controller)
                }
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), text)
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        @Test(arguments: Setter.allCases)
        private func anUnreadablePathIsRefused(setter: Setter) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try FileManager.default.createDirectory(
                    at: fixture.configStore.fileURL,
                    withIntermediateDirectories: true
                )
                await fixture.controller.reload()
                _ = fixture.applier.takeCalls()
                await #expect(throws: SettingsChangeError.notEditable) {
                    try await setter.run(fixture.controller)
                }
                #expect(fixture.controller.access == .unusable(.unreadable))
            }
        }

        @Test(arguments: Setter.allCases)
        private func aFileThatTurnedInvalidSinceTheLastReloadIsRefused(setter: Setter) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try fixture.write("{broken")
                await #expect(throws: SettingsChangeError.notEditable) {
                    try await setter.run(fixture.controller)
                }
                #expect(fixture.controller.access == .unusable(.invalid))
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), "{broken")
                #expect(fixture.applier.calls == [.folderChoice(false)])
            }
        }

        @Test(.enabled(if: getuid() != 0), arguments: Setter.allCases)
        private func aReadOnlyConfigDirectoryIsNotSaved(setter: Setter) async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try await fixture.launch(with: "{\"version\": 1}")
                try makeReadOnly(fixture.configDirectory)
                defer { restorePermissions(fixture.configDirectory) }
                let before = fixture.controller.settings
                await #expect(throws: SettingsChangeError.notSaved) {
                    try await setter.run(fixture.controller)
                }
                #expect(fixture.controller.settings == before)
                #expect(fixture.controller.access == .editable)
                #expect(fixture.applier.calls.isEmpty)
            }
        }

        // MARK: Opening the config file

        @Test func openingCreatesAMissingFile() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                let url = try await fixture.controller.prepareConfigFileForOpening()
                #expect(url == fixture.configStore.fileURL)
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), "{\n  \"version\" : 1\n}\n")
            }
        }

        @Test func openingLeavesAnExistingFileUnchanged() async throws {
            try await withTemporaryRoot { home in
                let fixture = Fixture(home: home)
                try fixture.write("{broken")
                let url = try await fixture.controller.prepareConfigFileForOpening()
                #expect(url == fixture.configStore.fileURL)
                expectSameBytes(String(decoding: try fixture.contents(), as: UTF8.self), "{broken")
            }
        }
    }
#endif
