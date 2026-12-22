import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct UserSettingsTests {
    private static let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

    private static let specExample = """
        {
          "version": 1,
          "notesDir": "~/Library/Mobile Documents/com~apple~CloudDocs/Notes",
          "hotkey": "ctrl+opt+n",
          "appearance": "system",
          "fontSize": 14,
          "textFont": "proportional",
          "codeFont": "monospaced",
          "hideOnDeactivate": false,
          "alwaysOnTop": true,
          "inactiveOpacity": 100,
          "hideScrollBars": true,
          "openNotesIn": "preview",
          "formatBar": false
        }
        """

    // Every key holds a valid value that differs from its default, so a key falling back is visible
    private static let nonDefaultMembers: [String: JSONValue] = [
        "notesDir": .string("/Volumes/Notes"),
        "hotkey": .string("cmd+shift+space"),
        "appearance": .string("dark"),
        "fontSize": .integer(20),
        "hideOnDeactivate": .bool(true),
        "textFont": .string("monospaced"),
        "codeFont": .string("Menlo"),
        "alwaysOnTop": .bool(false),
        "inactiveOpacity": .integer(55),
        "hideScrollBars": .bool(false),
        "openNotesIn": .string("edit"),
        "formatBar": .bool(true),
    ]

    // MARK: - Defaults

    @Test func emptyDocumentUsesDefaults() {
        let settings = UserSettings(file: ConfigFile(), homeDirectory: Self.home)
        #expect(settings.notesDirectory == nil)
        #expect(settings.hotkey == Shortcut(parsing: "ctrl+opt+n"))
        #expect(settings.hotkey?.description == "ctrl+opt+n")
        #expect(settings.appearance == .system)
        #expect(settings.fontSize == 14)
        #expect(!settings.hidesOnDeactivate)
        #expect(settings.textFont == .proportional)
        #expect(settings.codeFont == .monospaced)
        #expect(settings.isAlwaysOnTop)
        #expect(settings.inactiveOpacity == 100)
        #expect(settings.hidesScrollBars)
        #expect(settings.openNotesIn == .visual)
        #expect(!settings.showsFormatBar)
        #expect(settings.warnings.isEmpty)
        #expect(!settings.isReadOnly)
    }

    @Test(arguments: SettingKey.allCases)
    func emptyDocumentHasDefaultSources(key: SettingKey) {
        let settings = UserSettings(file: ConfigFile(), homeDirectory: Self.home)
        #expect(settings.source(of: key) == .default)
    }

    // MARK: - Values from the file

    @Test func specExampleIsRead() throws {
        let settings = try settings(Self.specExample)
        #expect(
            settings.notesDirectory
                == Self.home.appending(
                    path: "Library/Mobile Documents/com~apple~CloudDocs/Notes",
                    directoryHint: .isDirectory
                )
        )
        #expect(settings.hotkey?.description == "ctrl+opt+n")
        #expect(settings.appearance == .system)
        #expect(settings.fontSize == 14)
        #expect(!settings.hidesOnDeactivate)
        #expect(settings.textFont == .proportional)
        #expect(settings.codeFont == .monospaced)
        #expect(settings.warnings.isEmpty)
        #expect(!settings.isReadOnly)
    }

    @Test(arguments: SettingKey.allCases)
    func specExampleValuesComeFromFile(key: SettingKey) throws {
        #expect(try settings(Self.specExample).source(of: key) == .file)
    }

    @Test func nonDefaultValuesAreRead() throws {
        let settings = try settings(Self.nonDefaultMembers)
        #expect(settings.notesDirectory == URL(filePath: "/Volumes/Notes", directoryHint: .isDirectory))
        #expect(settings.hotkey?.description == "shift+cmd+space")
        #expect(settings.appearance == .dark)
        #expect(settings.fontSize == 20)
        #expect(settings.hidesOnDeactivate)
        #expect(settings.textFont == .monospaced)
        #expect(settings.codeFont == .family("Menlo"))
        #expect(!settings.isAlwaysOnTop)
        #expect(settings.inactiveOpacity == 55)
        #expect(!settings.hidesScrollBars)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: [
        "JetBrains Mono", " Menlo ", "Ame\u{0301}lie \u{65E5}\u{672C}", "Monospaced",
    ])
    func familyNameIsReadVerbatim(name: String) throws {
        let settings = try settings(["textFont": .string(name), "codeFont": .string(name)])
        #expect(settings.textFont == .family(name))
        #expect(settings.codeFont == .family(name))
        expectSameBytes(settings.textFont.rawValue, name)
        expectSameBytes(settings.codeFont.rawValue, name)
        #expect(settings.source(of: .textFont) == .file)
        #expect(settings.source(of: .codeFont) == .file)
        #expect(settings.warnings.isEmpty)
    }

    @Test func proportionalIsAValidTextFontOnly() throws {
        let valid = try settings(["textFont": .string("proportional")])
        #expect(valid.textFont == .proportional)
        #expect(valid.warnings.isEmpty)
        let invalid = try settings(["codeFont": .string("proportional")])
        #expect(invalid.codeFont == UserSettings.defaultCodeFont)
        #expect(invalid.warnings == [.invalidValue(.codeFont)])
    }

    @Test func fileWithOnlyEditorFontGivesDefaultsWithoutWarning() throws {
        let settings = try settings(["editorFont": .string("JetBrains Mono")])
        #expect(settings.textFont == UserSettings.defaultTextFont)
        #expect(settings.codeFont == UserSettings.defaultCodeFont)
        #expect(settings.warnings.isEmpty)
    }

    @Test func emptyHotkeyDisablesShortcut() throws {
        let settings = try settings(["hotkey": .string("")])
        #expect(settings.hotkey == nil)
        #expect(settings.source(of: .hotkey) == .file)
        #expect(settings.warnings.isEmpty)
    }

    @Test func hotkeyIsReadCaseInsensitively() throws {
        let settings = try settings(["hotkey": .string("CMD+Option+K")])
        #expect(settings.hotkey?.description == "opt+cmd+k")
        #expect(settings.source(of: .hotkey) == .file)
    }

    @Test(arguments: [
        ("{\"fontSize\": 10}", 10),
        ("{\"fontSize\": 32}", 32),
        ("{\"fontSize\": 16.0}", 16),
        ("{\"fontSize\": 1.6e1}", 16),
    ])
    func integralFontSizeInRangeIsValid(text: String, expected: Int) throws {
        let settings = try settings(text)
        #expect(settings.fontSize == expected)
        #expect(settings.source(of: .fontSize) == .file)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: [
        ("{\"alwaysOnTop\": false}", false, 100),
        ("{\"alwaysOnTop\": true}", true, 100),
        ("{\"inactiveOpacity\": 20}", true, 20),
        ("{\"inactiveOpacity\": 100}", true, 100),
        ("{\"inactiveOpacity\": 55.0}", true, 55),
    ])
    func windowOptionsInRangeAreValid(text: String, isAlwaysOnTop: Bool, opacity: Int) throws {
        let settings = try settings(text)
        #expect(settings.isAlwaysOnTop == isAlwaysOnTop)
        #expect(settings.inactiveOpacity == opacity)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: [("{\"hideScrollBars\": false}", false), ("{\"hideScrollBars\": true}", true), ("{}", true)])
    func hideScrollBarsIsReadFromFile(text: String, expected: Bool) throws {
        let settings = try settings(text)
        #expect(settings.hidesScrollBars == expected)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: [
        ("{\"formatBar\": true}", true), ("{\"formatBar\": false}", false), ("{\"formatBar\": null}", false),
        ("{}", false),
    ])
    func formatBarIsReadFromFile(text: String, expected: Bool) throws {
        let settings = try settings(text)
        #expect(settings.showsFormatBar == expected)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: [
        ("{\"openNotesIn\": \"markdown\"}", NoteOpenMode.markdown),
        ("{\"openNotesIn\": \"visual\"}", .visual),
        ("{\"openNotesIn\": \"edit\"}", .markdown),
        ("{\"openNotesIn\": \"preview\"}", .visual),
        ("{}", .visual),
    ])
    func openNotesInIsReadFromFile(text: String, expected: NoteOpenMode) throws {
        let settings = try settings(text)
        #expect(settings.openNotesIn == expected)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: [
        "{\"openNotesIn\": \"Visual\"}",
        "{\"openNotesIn\": true}",
        "{\"openNotesIn\": \"\"}",
    ])
    func invalidOpenNotesInFallsBackToVisualWithAWarning(text: String) throws {
        let settings = try settings(text)
        #expect(settings.openNotesIn == .visual)
        #expect(settings.source(of: .openNotesIn) == .default)
        #expect(settings.warnings == [.invalidValue(.openNotesIn)])
    }

    @Test(arguments: SettingKey.allCases)
    func nullUsesDefaultWithoutWarning(key: SettingKey) throws {
        var members = Self.nonDefaultMembers
        members[key.rawValue] = .null
        let settings = try settings(members)
        expectSameValues(settings, try self.settings(removing: key))
        #expect(settings.source(of: key) == .default)
        #expect(settings.warnings.isEmpty)
    }

    // MARK: - Invalid values

    @Test(arguments: [
        (SettingKey.notesDirectory, JSONValue.integer(1)),
        (.notesDirectory, .bool(true)),
        (.notesDirectory, .array([.string("/Notes")])),
        (.notesDirectory, .object([:])),
        (.notesDirectory, .string("")),
        (.notesDirectory, .string("Notes")),
        (.notesDirectory, .string("./Notes")),
        (.notesDirectory, .string("../Notes")),
        (.notesDirectory, .string("~user/x")),
        (.notesDirectory, .string("~user")),
        (.notesDirectory, .string("~Notes")),
        (.hotkey, .integer(1)),
        (.hotkey, .bool(false)),
        (.hotkey, .string("n")),
        (.hotkey, .string("shift+n")),
        (.hotkey, .string("ctrl + n")),
        (.hotkey, .string("ctrl+ctrl+n")),
        (.appearance, .string("Dark")),
        (.appearance, .string("auto")),
        (.appearance, .string("")),
        (.appearance, .integer(1)),
        (.fontSize, .integer(9)),
        (.fontSize, .integer(33)),
        (.fontSize, .integer(-14)),
        (.fontSize, .integer(Int64.max)),
        (.fontSize, .double(14.5)),
        (.fontSize, .double(1e20)),
        (.fontSize, .string("14")),
        (.fontSize, .bool(true)),
        (.hideOnDeactivate, .string("true")),
        (.hideOnDeactivate, .integer(1)),
        (.hideOnDeactivate, .integer(0)),
        (.textFont, .string("")),
        (.textFont, .bool(true)),
        (.codeFont, .string("")),
        (.codeFont, .string("proportional")),
        (.codeFont, .integer(5)),
        (.alwaysOnTop, .string("true")),
        (.alwaysOnTop, .integer(1)),
        (.hideScrollBars, .string("false")),
        (.hideScrollBars, .integer(0)),
        (.formatBar, .string("true")),
        (.formatBar, .integer(1)),
        (.formatBar, .double(0.5)),
        (.openNotesIn, .string("Preview")),
        (.openNotesIn, .string("")),
        (.openNotesIn, .bool(true)),
        (.openNotesIn, .integer(1)),
        (.inactiveOpacity, .integer(19)),
        (.inactiveOpacity, .integer(101)),
        (.inactiveOpacity, .integer(1)),
        (.inactiveOpacity, .integer(-60)),
        (.inactiveOpacity, .integer(Int64.max)),
        (.inactiveOpacity, .double(55.5)),
        (.inactiveOpacity, .double(1e20)),
        (.inactiveOpacity, .string("55")),
        (.inactiveOpacity, .bool(true)),
    ])
    func invalidValueFallsBackToDefault(key: SettingKey, value: JSONValue) throws {
        var members = Self.nonDefaultMembers
        members[key.rawValue] = value
        let settings = try settings(members)
        expectSameValues(settings, try self.settings(removing: key))
        #expect(settings.source(of: key) == .default)
        #expect(settings.warnings == [.invalidValue(key)])
    }

    @Test(arguments: [
        ("{\"fontSize\": 9.0}", SettingKey.fontSize),
        ("{\"fontSize\": 99999999999999999999}", .fontSize),
        ("{\"fontSize\": 14.000001}", .fontSize),
        ("{\"notesDir\": \"\"}", .notesDirectory),
    ])
    func invalidValueInFileTextIsReported(text: String, key: SettingKey) throws {
        let settings = try settings(text)
        #expect(settings.source(of: key) == .default)
        #expect(settings.warnings == [.invalidValue(key)])
    }

    // MARK: - Notes directory

    @Test func tildeExpandsToHome() throws {
        let settings = try settings(["notesDir": .string("~")])
        #expect(settings.notesDirectory == Self.home)
    }

    @Test func tildeSlashExpandsToHome() throws {
        let settings = try settings(["notesDir": .string("~/")])
        #expect(settings.notesDirectory == Self.home)
    }

    @Test func tildePathExpandsUnderHome() throws {
        let settings = try settings(["notesDir": .string("~/Notes")])
        #expect(settings.notesDirectory == Self.home.appending(path: "Notes", directoryHint: .isDirectory))
        #expect(settings.notesDirectory?.path(percentEncoded: false) == "/Users/someone/Notes/")
    }

    @Test func absolutePathIsUsedAsIs() throws {
        let settings = try settings(["notesDir": .string("/Volumes/Data/Notes")])
        #expect(settings.notesDirectory == URL(filePath: "/Volumes/Data/Notes", directoryHint: .isDirectory))
        #expect(settings.notesDirectory?.path(percentEncoded: false) == "/Volumes/Data/Notes/")
    }

    @Test func tildeInsideAbsolutePathIsNotExpanded() throws {
        let settings = try settings(["notesDir": .string("/data/~/Notes")])
        #expect(settings.notesDirectory?.path(percentEncoded: false) == "/data/~/Notes/")
    }

    @Test(arguments: [
        ("~/\u{0301}x", "/Users/someone/\u{0301}x/"),
        ("~/\u{0301}", "/Users/someone/\u{0301}/"),
        ("/\u{0301}Notes", "/\u{0301}Notes/"),
    ])
    func combiningMarkAfterSlashKeepsPathRule(path: String, expectedPath: String) throws {
        let settings = try settings(["notesDir": .string(path)])
        #expect(settings.source(of: .notesDirectory) == .file)
        #expect(settings.warnings.isEmpty)
        expectSameBytes(try #require(settings.notesDirectory).path(percentEncoded: false), expectedPath)
    }

    @Test(arguments: ["~\u{0301}", "~\u{0301}/x"])
    func combiningMarkOnTildeIsInvalid(path: String) throws {
        let settings = try settings(["notesDir": .string(path)])
        #expect(settings.source(of: .notesDirectory) == .default)
        #expect(settings.warnings == [.invalidValue(.notesDirectory)])
    }

    @Test func notesDirectoryUsesInjectedHome() throws {
        let otherHome = URL(filePath: "/home/other", directoryHint: .isDirectory)
        let file = try ConfigFile(parsing: Data("{\"notesDir\": \"~/Notes\"}".utf8))
        let settings = UserSettings(file: file, homeDirectory: otherHome)
        #expect(settings.notesDirectory?.path(percentEncoded: false) == "/home/other/Notes/")
    }

    // MARK: - Version

    @Test(arguments: [
        "{\"version\": \"1\"}", "{\"version\": 0}", "{\"version\": 0.5}", "{\"version\": true}",
    ])
    func invalidVersionWarnsAndIsWritable(text: String) throws {
        let settings = try settings(text)
        #expect(settings.warnings == [.invalidVersion])
        #expect(!settings.isReadOnly)
    }

    @Test(arguments: ["{\"version\": 2}", "{\"version\": 2.5}", "{\"version\": 1e20}"])
    func newerVersionWarnsAndIsReadOnly(text: String) throws {
        let settings = try settings(text)
        #expect(settings.warnings == [.newerVersion])
        #expect(settings.isReadOnly)
    }

    @Test func newerVersionStillAppliesUnderstoodSettings() throws {
        let settings = try settings("{\"version\": 2, \"fontSize\": 20, \"appearance\": \"dark\"}")
        #expect(settings.fontSize == 20)
        #expect(settings.appearance == .dark)
        #expect(settings.source(of: .fontSize) == .file)
        #expect(settings.isReadOnly)
    }

    @Test(arguments: ["{}", "{\"version\": null}", "{\"version\": 1}"])
    func supportedVersionHasNoWarning(text: String) throws {
        let settings = try settings(text)
        #expect(settings.warnings.isEmpty)
        #expect(!settings.isReadOnly)
    }

    // MARK: - Warning order

    @Test func versionWarningComesFirstThenKeysInDeclarationOrder() throws {
        let settings = try settings(
            """
            {
              "codeFont": "proportional",
              "textFont": "",
              "fontSize": 99,
              "version": 3,
              "notesDir": "relative",
              "hideOnDeactivate": "yes",
              "hotkey": "n",
              "appearance": "Dark"
            }
            """
        )
        #expect(
            settings.warnings == [
                .newerVersion,
                .invalidValue(.notesDirectory),
                .invalidValue(.hotkey),
                .invalidValue(.appearance),
                .invalidValue(.fontSize),
                .invalidValue(.hideOnDeactivate),
                .invalidValue(.textFont),
                .invalidValue(.codeFont),
            ]
        )
    }

    @Test func unknownKeysDoNotWarn() throws {
        let settings = try settings("{\"futureSetting\": \"anything\", \"fontSize\": 12}")
        #expect(settings.warnings.isEmpty)
        #expect(settings.fontSize == 12)
    }

    // MARK: - Helpers

    private func settings(_ text: String) throws -> UserSettings {
        UserSettings(file: try ConfigFile(parsing: Data(text.utf8)), homeDirectory: Self.home)
    }

    private func settings(_ members: [String: JSONValue]) throws -> UserSettings {
        let data = try JSONEncoder().encode(JSONValue.object(members))
        return UserSettings(file: try ConfigFile(parsing: data), homeDirectory: Self.home)
    }

    private func settings(removing key: SettingKey) throws -> UserSettings {
        var members = Self.nonDefaultMembers
        members[key.rawValue] = nil
        return try settings(members)
    }

    private func expectSameValues(
        _ actual: UserSettings,
        _ expected: UserSettings,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(actual.notesDirectory == expected.notesDirectory, sourceLocation: sourceLocation)
        #expect(actual.hotkey == expected.hotkey, sourceLocation: sourceLocation)
        #expect(actual.appearance == expected.appearance, sourceLocation: sourceLocation)
        #expect(actual.fontSize == expected.fontSize, sourceLocation: sourceLocation)
        #expect(actual.hidesOnDeactivate == expected.hidesOnDeactivate, sourceLocation: sourceLocation)
        #expect(actual.textFont == expected.textFont, sourceLocation: sourceLocation)
        #expect(actual.codeFont == expected.codeFont, sourceLocation: sourceLocation)
        #expect(actual.isAlwaysOnTop == expected.isAlwaysOnTop, sourceLocation: sourceLocation)
        #expect(actual.inactiveOpacity == expected.inactiveOpacity, sourceLocation: sourceLocation)
        #expect(actual.hidesScrollBars == expected.hidesScrollBars, sourceLocation: sourceLocation)
        #expect(actual.showsFormatBar == expected.showsFormatBar, sourceLocation: sourceLocation)
        for key in SettingKey.allCases {
            #expect(actual.source(of: key) == expected.source(of: key), sourceLocation: sourceLocation)
        }
    }
}
