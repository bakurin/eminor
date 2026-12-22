import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ConfigFileTests {
    private static let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

    // An invalid `appearance` and unknown keys, which an edit of another key must keep as they are
    private static let editedDocument = """
        {
          "version": 1,
          "appearance": "Dark",
          "fontSize": 12,
          "futureFlag": true,
          "futureList": [1, "two", {"three": 3}],
          "futureObject": {"nested": [false, null]}
        }
        """

    private static let editedValues: [String: JSONValue] = [
        "version": .integer(1),
        "appearance": .string("Dark"),
        "fontSize": .integer(12),
        "futureFlag": .bool(true),
        "futureList": .array([.integer(1), .string("two"), .object(["three": .integer(3)])]),
        "futureObject": .object(["nested": .array([.bool(false), .null])]),
    ]

    private static let specExample = """
        {
          "version": 1,
          "notesDir": "~/Library/Mobile Documents/com~apple~CloudDocs/Notes",
          "hotkey": "ctrl+opt+n",
          "appearance": "system",
          "fontSize": 14,
          "textFont": "monospaced",
          "hideOnDeactivate": false
        }
        """

    // MARK: - Parsing

    @Test func parsesSpecExample() throws {
        let file = try parse(Self.specExample)
        #expect(
            file.values == [
                "version": .integer(1),
                "notesDir": .string("~/Library/Mobile Documents/com~apple~CloudDocs/Notes"),
                "hotkey": .string("ctrl+opt+n"),
                "appearance": .string("system"),
                "fontSize": .integer(14),
                "textFont": .string("monospaced"),
                "hideOnDeactivate": .bool(false),
            ]
        )
    }

    @Test(arguments: ["", " ", "\n", " \t\r\n  \n", "\u{FEFF}", "\u{FEFF}\n"])
    func emptyOrWhitespaceOnlyDataIsEmptyDocument(text: String) throws {
        let file = try parse(text)
        #expect(file.values.isEmpty)
        #expect(file == ConfigFile())
    }

    @Test func acceptsByteOrderMark() throws {
        let file = try parse("\u{FEFF}{\"fontSize\": 12}")
        #expect(file.values == ["fontSize": .integer(12)])
    }

    @Test(arguments: [
        "{",
        "{\"a\": }",
        "{,}",
        "{\"a\": 1,,}",
        "{a: 1}",
        "{'a': 1}",
        "// comment\n{}",
        "nope",
        "{} {}",
        "{\"a\": NaN}",
        "1e400",
        "{\"unknown\": 1e400}",
        "{\"unknown\": [1, {\"deep\": -1e400}]}",
        "\u{000C}",
        "\u{00A0}",
        " \u{000C}\n",
    ])
    func invalidJSONIsRejected(text: String) {
        #expect(throws: ConfigError.invalidJSON) {
            try parse(text)
        }
    }

    @Test(
        arguments: [
            [0x7B, 0x22, 0x61, 0x22, 0x3A, 0x22, 0xFF, 0x22, 0x7D],
            [0x7B, 0x22, 0xFF, 0x22, 0x3A, 0x31, 0x7D],
            [0xC3, 0x28],
        ] as [[UInt8]]
    )
    func invalidUTF8IsRejected(bytes: [UInt8]) {
        #expect(throws: ConfigError.invalidJSON) {
            try ConfigFile(parsing: Data(bytes))
        }
    }

    // A limit of the JSON reader: only UTF-8 blank files read as an empty document
    @Test(
        arguments: [
            [0xFF, 0xFE],
            [0xFF, 0xFE, 0x20, 0x00, 0x0A, 0x00],
            [0xFE, 0xFF, 0x00, 0x20],
        ] as [[UInt8]]
    )
    func blankUTF16IsRejected(bytes: [UInt8]) {
        #expect(throws: ConfigError.invalidJSON) {
            try ConfigFile(parsing: Data(bytes))
        }
    }

    @Test(arguments: ["[]", "[{}]", "\"x\"", "1", "true", "null"])
    func nonObjectIsRejected(text: String) {
        #expect(throws: ConfigError.notAnObject) {
            try parse(text)
        }
    }

    @Test func trailingCommaIsAcceptedAndDroppedOnWrite() throws {
        expectSameBytes(
            try serialize("{\"version\": 1, \"list\": [1,],}"),
            "{\n  \"list\" : [\n    1\n  ],\n  \"version\" : 1\n}\n"
        )
    }

    @Test func duplicateKeysKeepFirstValue() throws {
        let file = try parse("{\"fontSize\": 12, \"fontSize\": 20}")
        #expect(file.values == ["fontSize": .integer(12)])
    }

    @Test func canonicallyEquivalentKeysCollapseToTheFirst() throws {
        let file = try parse("{\"caf\u{00E9}\": 1, \"cafe\u{0301}\": 2}")
        #expect(file.values.count == 1)
        #expect(file.values["caf\u{00E9}"] == .integer(1))
    }

    @Test func numberTooSmallToRepresentReadsAsZero() throws {
        let file = try parse("{\"tiny\": -1e-400}")
        #expect(file.values["tiny"] == .integer(0))
    }

    @Test func utf16InputIsAcceptedAndWrittenAsUTF8() throws {
        var data = Data([0xFF, 0xFE])
        for unit in "{\"fontSize\": 12}".utf16 {
            data.append(UInt8(truncatingIfNeeded: unit))
            data.append(UInt8(truncatingIfNeeded: unit >> 8))
        }
        let file = try ConfigFile(parsing: data)
        #expect(file.values == ["fontSize": .integer(12)])
        expectSameBytes(try utf8String(file.serialized()), "{\n  \"fontSize\" : 12,\n  \"version\" : 1\n}\n")
    }

    @Test func byteOrderMarkIsNotWrittenBack() throws {
        expectSameBytes(try serialize("\u{FEFF}{\"fontSize\": 12}"), "{\n  \"fontSize\" : 12,\n  \"version\" : 1\n}\n")
    }

    // MARK: - Version

    @Test(arguments: [
        ("{}", ConfigFile.Version.supported),
        ("{\"version\": null}", .supported),
        ("{\"version\": 1}", .supported),
        ("{\"version\": 1.0}", .supported),
        ("{\"version\": \"1\"}", .invalid),
        ("{\"version\": 0}", .invalid),
        ("{\"version\": -1}", .invalid),
        ("{\"version\": 0.5}", .invalid),
        ("{\"version\": true}", .invalid),
        ("{\"version\": [1]}", .invalid),
        ("{\"version\": 2}", .newer),
        ("{\"version\": 2.5}", .newer),
        ("{\"version\": 1e20}", .newer),
    ])
    func classifiesVersion(text: String, expected: ConfigFile.Version) throws {
        #expect(try parse(text).version == expected)
    }

    @Test(arguments: [
        "{}", "{\"version\": null}", "{\"version\": 1}", "{\"version\": \"1\"}", "{\"version\": 0}",
        "{\"version\": 0.5}", "{\"version\": true}",
    ])
    func supportedOrInvalidVersionIsWritable(text: String) throws {
        #expect(try !parse(text).isReadOnly)
    }

    @Test(arguments: ["{\"version\": 2}", "{\"version\": 2.5}", "{\"version\": 1e20}"])
    func newerVersionIsReadOnly(text: String) throws {
        #expect(try parse(text).isReadOnly)
    }

    @Test func emptyDocumentIsWritable() {
        #expect(!ConfigFile().isReadOnly)
        #expect(ConfigFile().version == .supported)
    }

    // MARK: - Serialisation

    @Test func serialisesSpecExampleCanonically() throws {
        let expected = """
            {
              "appearance" : "system",
              "fontSize" : 14,
              "hideOnDeactivate" : false,
              "hotkey" : "ctrl+opt+n",
              "notesDir" : "~/Library/Mobile Documents/com~apple~CloudDocs/Notes",
              "textFont" : "monospaced",
              "version" : 1
            }

            """
        expectSameBytes(try serialize(Self.specExample), expected)
    }

    @Test func emptyDocumentGainsVersion() throws {
        expectSameBytes(try utf8String(ConfigFile().serialized()), "{\n  \"version\" : 1\n}\n")
    }

    @Test(arguments: ["{}", "{\"version\": null}", "", "  \n"])
    func missingOrNullVersionIsWrittenAsOne(text: String) throws {
        expectSameBytes(try serialize(text), "{\n  \"version\" : 1\n}\n")
    }

    @Test(arguments: [
        ("{\"version\": \"1\"}", "{\n  \"version\" : \"1\"\n}\n"),
        ("{\"version\": 0.5}", "{\n  \"version\" : 0.5\n}\n"),
        ("{\"version\": 2}", "{\n  \"version\" : 2\n}\n"),
    ])
    func presentVersionIsKeptAsWritten(text: String, expected: String) throws {
        expectSameBytes(try serialize(text), expected)
    }

    @Test func slashesAndTildesAreNotEscaped() throws {
        expectSameBytes(
            try serialize("{\"notesDir\": \"\\/Users\\/me\\/~notes\", \"version\": 1}"),
            "{\n  \"notesDir\" : \"/Users/me/~notes\",\n  \"version\" : 1\n}\n"
        )
    }

    @Test func stringEscapesAreRewrittenAsPlainCharacters() throws {
        expectSameBytes(
            try serialize("{\"name\": \"caf\\u00e9\", \"version\": 1}"),
            "{\n  \"name\" : \"caf\u{00E9}\",\n  \"version\" : 1\n}\n"
        )
    }

    @Test func keysAreSortedAndOutputEndsWithNewline() throws {
        let output = try serialize("{\"zeta\": 1, \"alpha\": 2, \"version\": 1, \"Mid\": 3}")
        expectSameBytes(output, "{\n  \"Mid\" : 3,\n  \"alpha\" : 2,\n  \"version\" : 1,\n  \"zeta\" : 1\n}\n")
    }

    @Test func duplicateKeysAreWrittenOnceWithFirstValue() throws {
        expectSameBytes(
            try serialize("{\"version\": 1, \"fontSize\": 12, \"fontSize\": 20}"),
            "{\n  \"fontSize\" : 12,\n  \"version\" : 1\n}\n"
        )
    }

    @Test func unknownKeysSurviveRoundTrip() throws {
        let original = try parse(
            """
            {
              "futureFlag": true,
              "futureCount": -7,
              "futureRatio": 0.25,
              "futureName": "x",
              "futureNothing": null,
              "futureList": [1, "two", [3], {"four": 4}, []],
              "futureObject": {"nested": {"deeper": [false, null]}, "empty": {}},
              "fontSize": "not a number"
            }
            """
        )
        let reparsed = try ConfigFile(parsing: original.serialized())
        var expected = original.values
        expected["version"] = .integer(1)
        #expect(reparsed.values == expected)
    }

    @Test func serialisationIsStable() throws {
        let once = try parse(Self.specExample).serialized()
        let twice = try ConfigFile(parsing: once).serialized()
        expectSameBytes(try utf8String(twice), try utf8String(once))
    }

    @Test func versionAddedOnWriteIsNotPartOfTheDocument() throws {
        let file = try parse("{\"fontSize\": 12}")
        expectSameBytes(try utf8String(file.serialized()), "{\n  \"fontSize\" : 12,\n  \"version\" : 1\n}\n")
        #expect(file.values == ["fontSize": .integer(12)])
    }

    @Test(arguments: ["14.0", "1.4e1", "140e-1"])
    func integralFloatingPointNumberIsWrittenAsInteger(literal: String) throws {
        let file = try parse("{\"fontSize\": \(literal), \"futureRatio\": 2.50, \"version\": 1}")
        expectSameBytes(
            try utf8String(file.serialized()),
            "{\n  \"fontSize\" : 14,\n  \"futureRatio\" : 2.5,\n  \"version\" : 1\n}\n"
        )
    }

    // MARK: - Editing

    @Test(arguments: [
        (SettingKey.notesDirectory, "~", JSONValue.string("~")),
        (.notesDirectory, "~/Notes", .string("~/Notes")),
        (
            .notesDirectory, "~/Library/Mobile Documents/com~apple~CloudDocs/Notes",
            .string("~/Library/Mobile Documents/com~apple~CloudDocs/Notes")
        ),
        (.notesDirectory, "/Volumes/Notes", .string("/Volumes/Notes")),
        (.hotkey, "ctrl+opt+n", .string("ctrl+opt+n")),
        (.hotkey, "CMD+Shift+Space", .string("shift+cmd+space")),
        (.hotkey, "alt+control+k", .string("ctrl+opt+k")),
        (.hotkey, "", .string("")),
        (.appearance, "system", .string("system")),
        (.appearance, "light", .string("light")),
        (.appearance, "dark", .string("dark")),
        (.fontSize, "10", .integer(10)),
        (.fontSize, "14", .integer(14)),
        (.fontSize, "014", .integer(14)),
        (.fontSize, "32", .integer(32)),
        (.hideOnDeactivate, "true", .bool(true)),
        (.hideOnDeactivate, "false", .bool(false)),
        (.textFont, "monospaced", .string("monospaced")),
        (.textFont, "proportional", .string("proportional")),
        (.textFont, "JetBrains Mono", .string("JetBrains Mono")),
        (.textFont, "Monospaced", .string("Monospaced")),
        (.textFont, "serif", .string("serif")),
        (.codeFont, "monospaced", .string("monospaced")),
        (.codeFont, "JetBrains Mono", .string("JetBrains Mono")),
        (.codeFont, "Proportional", .string("Proportional")),
        (.alwaysOnTop, "true", .bool(true)),
        (.alwaysOnTop, "false", .bool(false)),
        (.hideScrollBars, "true", .bool(true)),
        (.hideScrollBars, "false", .bool(false)),
        (.formatBar, "true", .bool(true)),
        (.formatBar, "false", .bool(false)),
        (.openNotesIn, "visual", .string("visual")),
        (.openNotesIn, "markdown", .string("markdown")),
        (.openNotesIn, "preview", .string("visual")),
        (.openNotesIn, "edit", .string("markdown")),
        (.inactiveOpacity, "20", .integer(20)),
        (.inactiveOpacity, "080", .integer(80)),
        (.inactiveOpacity, "100", .integer(100)),
    ])
    func setStoresValidValue(key: SettingKey, text: String, stored: JSONValue) throws {
        var file = try parse("{\"version\": 1}")
        try file.set(key, to: text)
        #expect(file.values == ["version": .integer(1), key.rawValue: stored])
        let settings = UserSettings(file: file, homeDirectory: Self.home)
        #expect(settings.source(of: key) == .file)
        #expect(settings.warnings.isEmpty)
    }

    @Test func setValuesAreReadBackAsTyped() throws {
        var file = ConfigFile()
        try file.set(.notesDirectory, to: "~/Notes")
        try file.set(.hotkey, to: "Cmd+Shift+Space")
        try file.set(.appearance, to: "dark")
        try file.set(.fontSize, to: "020")
        try file.set(.hideOnDeactivate, to: "true")
        try file.set(.textFont, to: "proportional")
        try file.set(.codeFont, to: "Menlo")
        try file.set(.alwaysOnTop, to: "false")
        try file.set(.inactiveOpacity, to: "080")
        try file.set(.hideScrollBars, to: "false")
        try file.set(.openNotesIn, to: "markdown")
        let settings = UserSettings(file: file, homeDirectory: Self.home)
        #expect(settings.notesDirectory == Self.home.appending(path: "Notes", directoryHint: .isDirectory))
        #expect(settings.hotkey?.description == "shift+cmd+space")
        #expect(settings.appearance == .dark)
        #expect(settings.fontSize == 20)
        #expect(settings.hidesOnDeactivate)
        #expect(settings.textFont == .proportional)
        #expect(settings.codeFont == .family("Menlo"))
        #expect(!settings.isAlwaysOnTop)
        #expect(settings.inactiveOpacity == 80)
        #expect(!settings.hidesScrollBars)
        #expect(settings.warnings.isEmpty)
    }

    @Test(arguments: ["Ame\u{0301}lie \u{65E5}\u{672C}", " Menlo ", "JetBrains Mono"])
    func familyNameSurvivesSetSerializeAndParseByteForByte(name: String) throws {
        var file = ConfigFile()
        try file.set(.textFont, to: name)
        try file.set(.codeFont, to: name)
        let reparsed = try ConfigFile(parsing: file.serialized())
        let settings = UserSettings(file: reparsed, homeDirectory: Self.home)
        #expect(settings.textFont == .family(name))
        #expect(settings.codeFont == .family(name))
        expectSameBytes(settings.textFont.rawValue, name)
        expectSameBytes(settings.codeFont.rawValue, name)
        expectSameBytes(try utf8String(file.serialized()), try utf8String(reparsed.serialized()))
    }

    @Test func writingAnotherKeyKeepsALeftoverEditorFontByteForByte() throws {
        var file = try parse("{\"editorFont\": \"Ame\u{0301}lie\", \"version\": 1}")
        try file.set(.fontSize, to: "20")
        let reparsed = try ConfigFile(parsing: file.serialized())
        guard case .string(let kept)? = reparsed.values["editorFont"] else {
            Issue.record("editorFont was dropped")
            return
        }
        expectSameBytes(kept, "Ame\u{0301}lie")
        #expect(UserSettings(file: reparsed, homeDirectory: Self.home).warnings.isEmpty)
    }

    @Test func emptyHotkeyIsStoredAndDisablesShortcut() throws {
        var file = ConfigFile()
        try file.set(.hotkey, to: "")
        let settings = UserSettings(file: file, homeDirectory: Self.home)
        #expect(settings.hotkey == nil)
        #expect(settings.source(of: .hotkey) == .file)
    }

    @Test(arguments: [
        (SettingKey.notesDirectory, ""),
        (.notesDirectory, "Notes"),
        (.notesDirectory, "./Notes"),
        (.notesDirectory, "~user/x"),
        (.notesDirectory, "~Notes"),
        (.hotkey, "n"),
        (.hotkey, "shift+n"),
        (.hotkey, "ctrl + n"),
        (.hotkey, "ctrl+ctrl+n"),
        (.hotkey, "ctrl+f21"),
        (.appearance, "Dark"),
        (.appearance, "auto"),
        (.appearance, ""),
        (.fontSize, "+14"),
        (.fontSize, "-14"),
        (.fontSize, ""),
        (.fontSize, "99999999999999999999"),
        (.fontSize, "9"),
        (.fontSize, "33"),
        (.fontSize, "0"),
        (.fontSize, "14.5"),
        (.fontSize, "14.0"),
        (.fontSize, " 14"),
        (.fontSize, "14 "),
        (.fontSize, "1e1"),
        (.fontSize, "0x10"),
        (.fontSize, "\u{0661}\u{0664}"),
        (.fontSize, "\u{FF11}\u{FF14}"),
        (.hideOnDeactivate, "TRUE"),
        (.hideOnDeactivate, "yes"),
        (.hideOnDeactivate, "1"),
        (.hideOnDeactivate, ""),
        (.textFont, ""),
        (.codeFont, ""),
        (.codeFont, "proportional"),
        (.alwaysOnTop, "yes"),
        (.alwaysOnTop, "TRUE"),
        (.alwaysOnTop, ""),
        (.hideScrollBars, "no"),
        (.hideScrollBars, "FALSE"),
        (.hideScrollBars, ""),
        (.formatBar, "yes"),
        (.formatBar, "TRUE"),
        (.formatBar, ""),
        (.openNotesIn, "Visual"),
        (.openNotesIn, "true"),
        (.openNotesIn, ""),
        (.inactiveOpacity, "+80"),
        (.inactiveOpacity, "80.5"),
        (.inactiveOpacity, "19"),
        (.inactiveOpacity, "101"),
        (.inactiveOpacity, ""),
    ])
    func setRejectsInvalidValue(key: SettingKey, text: String) throws {
        let original = try parse(Self.editedDocument)
        var file = original
        #expect(throws: SettingValueError.invalidValue(key)) {
            try file.set(key, to: text)
        }
        #expect(file == original)
    }

    @Test func setKeepsOtherKeysUnknownKeysAndInvalidValues() throws {
        var file = try parse(Self.editedDocument)
        try file.set(.fontSize, to: "20")
        var expected = Self.editedValues
        expected["fontSize"] = .integer(20)
        #expect(file.values == expected)
    }

    @Test func setReplacesInvalidValueOfSameKey() throws {
        var file = try parse(Self.editedDocument)
        try file.set(.appearance, to: "light")
        let settings = UserSettings(file: file, homeDirectory: Self.home)
        #expect(settings.appearance == .light)
        #expect(settings.warnings.isEmpty)
        #expect(file.values["futureObject"] == .object(["nested": .array([.bool(false), .null])]))
    }

    @Test func setOfCurrentValueLeavesDocumentEqual() throws {
        let original = try parse(Self.editedDocument)
        var file = original
        try file.set(.fontSize, to: "12")
        #expect(file == original)
    }

    @Test func unsetRemovesKeyAndFallsBackToDefault() throws {
        var file = try parse(Self.editedDocument)
        file.unset(.fontSize)
        #expect(file.values["fontSize"] == nil)
        let settings = UserSettings(file: file, homeDirectory: Self.home)
        #expect(settings.fontSize == 14)
        #expect(settings.source(of: .fontSize) == .default)
        var expected = Self.editedValues
        expected["fontSize"] = nil
        #expect(file.values == expected)
    }

    @Test func unsetRemovesInvalidValue() throws {
        var file = try parse(Self.editedDocument)
        file.unset(.appearance)
        let settings = UserSettings(file: file, homeDirectory: Self.home)
        #expect(settings.warnings.isEmpty)
        #expect(file.values["appearance"] == nil)
    }

    @Test(arguments: SettingKey.allCases)
    func unsetOfMissingKeyIsNoOp(key: SettingKey) throws {
        let original = try parse("{\"futureFlag\": true}")
        var file = original
        file.unset(key)
        #expect(file == original)
    }

    // MARK: - Helpers

    private func parse(_ text: String) throws -> ConfigFile {
        try ConfigFile(parsing: Data(text.utf8))
    }

    private func serialize(_ text: String) throws -> String {
        try utf8String(try parse(text).serialized())
    }

    // Lenient decoding would turn invalid bytes into U+FFFD before the comparison sees them
    private func utf8String(_ data: Data) throws -> String {
        try #require(String(validating: data, as: UTF8.self))
    }
}
