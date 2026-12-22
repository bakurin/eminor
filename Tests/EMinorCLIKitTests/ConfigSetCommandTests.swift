import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigSetCommandTests {
    @Test(arguments: [
        ("notesDir", "~/Notes", JSONValue.string("~/Notes")),
        ("notesDir", "/Users/someone/Notes/", .string("/Users/someone/Notes/")),
        ("hotkey", "CMD+Option+N", .string("opt+cmd+n")),
        ("hotkey", "alt+shift+command+f12", .string("opt+shift+cmd+f12")),
        ("hotkey", "", .string("")),
        ("appearance", "dark", .string("dark")),
        ("fontSize", "014", .integer(14)),
        ("fontSize", "32", .integer(32)),
        ("hideOnDeactivate", "true", .bool(true)),
        ("hideOnDeactivate", "false", .bool(false)),
        ("textFont", "proportional", .string("proportional")),
        ("textFont", "JetBrains Mono", .string("JetBrains Mono")),
        ("textFont", "serif", .string("serif")),
        ("textFont", "Proportional", .string("Proportional")),
        ("codeFont", "monospaced", .string("monospaced")),
        ("codeFont", "JetBrains Mono", .string("JetBrains Mono")),
        ("codeFont", "Proportional", .string("Proportional")),
        ("alwaysOnTop", "false", .bool(false)),
        ("hideScrollBars", "false", .bool(false)),
        ("openNotesIn", "markdown", .string("markdown")),
        ("openNotesIn", "visual", .string("visual")),
        ("openNotesIn", "edit", .string("markdown")),
        ("openNotesIn", "preview", .string("visual")),
        ("formatBar", "true", .bool(true)),
        ("formatBar", "false", .bool(false)),
        ("inactiveOpacity", "20", .integer(20)),
        ("inactiveOpacity", "100", .integer(100)),
    ])
    func setStoresAValidValue(key: String, value: String, stored: JSONValue) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"custom": [1, 2], "version": 1}"#)

            let result = await fixture.run("set", key, value)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            let values = try fixture.storedValues()
            #expect(values[key] == stored)
            #expect(values["custom"] == .array([.integer(1), .integer(2)]))
        }
    }

    @Test(arguments: [("CMD+Option+N", "opt+cmd+n"), ("shift+control+F1", "ctrl+shift+f1")])
    func getPrintsTheHotkeyAsSetInCanonicalForm(value: String, canonical: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            _ = await fixture.run("set", "hotkey", value)
            let result = await fixture.run("get", "hotkey")

            expectSameBytes(result.standardOutput, canonical + "\n")
        }
    }

    @Test(arguments: [
        ("textFont", " Menlo "), ("textFont", "Ame\u{0301}lie \u{65E5}\u{672C}"), ("textFont", "Fira Code"),
        ("codeFont", " Menlo "), ("codeFont", "Ame\u{0301}lie \u{65E5}\u{672C}"), ("codeFont", "Fira Code"),
    ])
    func getPrintsTheFamilyNameAsSetByteForByte(key: String, name: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let setResult = await fixture.run("set", key, name)
            let result = await fixture.run("get", key)

            #expect(setResult.exitCode == 0)
            #expect(try fixture.storedValues()[key] == .string(name))
            expectSameBytes(result.standardOutput, name + "\n")
        }
    }

    @Test func setLeavesAnOldOpenNotesInNameAndGetPrintsTheNewOne() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"openNotesIn": "preview", "version": 1}"#)

            let result = await fixture.run("set", "fontSize", "16")
            let report = await fixture.run("get", "openNotesIn")

            #expect(result.exitCode == 0)
            #expect(try fixture.storedValues()["openNotesIn"] == .string("preview"))
            expectSameBytes(report.standardOutput, "visual\n")
            expectSameBytes(report.standardError, "")
        }
    }

    @Test func setCreatesAMissingFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("set", "fontSize", "16")

            #expect(result.exitCode == 0)
            expectSameBytes(
                String(decoding: try fixture.configBytes(), as: UTF8.self),
                """
                {
                  "fontSize" : 16,
                  "version" : 1
                }

                """
            )
        }
    }

    @Test(arguments: [
        ("notesDir", "Notes", "notesDir must be ~, a path starting with ~/, or an absolute path"),
        ("notesDir", "", "notesDir must be ~, a path starting with ~/, or an absolute path"),
        ("fontSize", "+14", "fontSize must be a whole number from 10 to 32"),
        ("fontSize", "33", "fontSize must be a whole number from 10 to 32"),
        ("appearance", "Dark", "appearance must be system, light or dark"),
        ("hideOnDeactivate", "yes", "hideOnDeactivate must be true or false"),
        ("textFont", "", "textFont must be monospaced, proportional or a font family name"),
        ("codeFont", "", "codeFont must be monospaced or a font family name"),
        ("codeFont", "proportional", "codeFont must be monospaced or a font family name"),
        ("alwaysOnTop", "yes", "alwaysOnTop must be true or false"),
        ("hideScrollBars", "yes", "hideScrollBars must be true or false"),
        ("openNotesIn", "Preview", "openNotesIn must be visual or markdown"),
        ("openNotesIn", "", "openNotesIn must be visual or markdown"),
        ("formatBar", "yes", "formatBar must be true or false"),
        ("formatBar", "1", "formatBar must be true or false"),
        ("formatBar", "", "formatBar must be true or false"),
        ("inactiveOpacity", "10", "inactiveOpacity must be a whole number from 20 to 100"),
        ("inactiveOpacity", "abc", "inactiveOpacity must be a whole number from 20 to 100"),
        ("inactiveOpacity", "80.5", "inactiveOpacity must be a whole number from 20 to 100"),
        ("inactiveOpacity", "101", "inactiveOpacity must be a whole number from 20 to 100"),
        ("hotkey", "shift+n", Settings.rules(of: .hotkey)),
    ])
    func setRejectsAnInvalidValueAndLeavesTheFileUnchanged(key: String, value: String, rules: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            let original = "{\"fontSize\":12}"
            try fixture.writeConfig(original)

            let text = await fixture.run("set", key, value)
            let json = await fixture.run("set", key, value, "--json")

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "error: \(rules)\n")
            #expect(json.exitCode == 1)
            let object = try #require(try json.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "invalid_argument")
            #expect(object["error"]?["message"] as? String == rules)
            #expect(try fixture.configBytes() == Data(original.utf8))
        }
    }

    @Test func setWithAnInvalidValueCreatesNoFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("set", "fontSize", "huge")

            #expect(result.exitCode == 1)
            #expect(!fixture.configExists())
        }
    }

    @Test func setThroughADanglingSymbolicLinkIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            let target = root.appending(path: "dotfiles/config.json")
            try FileManager.default.createDirectory(
                at: fixture.configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.createSymbolicLink(at: fixture.configURL, withDestinationURL: target)

            let result = await fixture.run("set", "fontSize", "16", "--json")

            #expect(result.exitCode == 1)
            let object = try #require(try result.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "io_error")
            let destination = try FileManager.default.destinationOfSymbolicLink(
                atPath: fixture.configURL.path(percentEncoded: false)
            )
            #expect(destination == target.path(percentEncoded: false))
            #expect(!FileManager.default.fileExists(atPath: target.path(percentEncoded: false)))
        }
    }

    @Test(.enabled(if: getuid() != 0))
    func setIntoAConfigFolderThatCannotBeWrittenIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            let folder = fixture.configURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            }

            let result = await fixture.run("set", "fontSize", "16", "--json")

            #expect(result.exitCode == 1)
            let object = try #require(try result.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "io_error")
            #expect(!fixture.configExists())
        }
    }

    @Test(.enabled(if: getuid() != 0))
    func setOnAConfigFileThatCannotBeReadIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"fontSize": 12}"#)
            let file = fixture.configURL.path(percentEncoded: false)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file)
            }

            let result = await fixture.run("set", "fontSize", "16")

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: could not read the config file at "))
        }
    }

    @Test func setWritesThroughASymbolicLink() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            let target = root.appending(path: "dotfiles.json")
            try Data(#"{"fontSize": 12}"#.utf8).write(to: target)
            try FileManager.default.createDirectory(
                at: fixture.configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.createSymbolicLink(at: fixture.configURL, withDestinationURL: target)

            let result = await fixture.run("set", "fontSize", "16")

            #expect(result.exitCode == 0)
            let stored = try ConfigFile(parsing: Data(contentsOf: target))
            #expect(stored.values["fontSize"] == .integer(16))
        }
    }

    @Test func setReportsTheFileValueAsWrittenIgnoringOverrides() async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]

            let result = await fixture.run("set", "notesDir", "~/Notes", "--dir", "/from/flag", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object.count == 3)
            #expect(object["key"] as? String == "notesDir")
            #expect(object["value"] as? String == "~/Notes")
            #expect(object["source"] as? String == "file")
        }
    }

    @Test func setReportsTheValueTypes() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let fontSize = await fixture.run("set", "fontSize", "016", "--json")
            let hide = await fixture.run("set", "hideOnDeactivate", "true", "--json")
            let hotkey = await fixture.run("set", "hotkey", "OPTION+CTRL+K", "--json")

            let fontSizeObject = try #require(try fontSize.decodedStandardOutput() as? [String: Any])
            #expect(fontSizeObject["value"] as? Int == 16)
            let hideObject = try #require(try hide.decodedStandardOutput() as? [String: Any])
            #expect(hideObject["value"] as? Bool == true)
            let hotkeyObject = try #require(try hotkey.decodedStandardOutput() as? [String: Any])
            #expect(hotkeyObject["value"] as? String == "ctrl+opt+k")
        }
    }

    @Test func setWarnsAboutAnotherKeysInvalidValueAndKeepsIt() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big"}"#)

            let result = await fixture.run("set", "appearance", "dark", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, ConfigFixture.invalidFontSizeWarning)
            let values = try fixture.storedValues()
            #expect(values["fontSize"] == .string("big"))
            #expect(values["appearance"] == .string("dark"))
        }
    }

    @Test func setWarnsAboutAnInvalidVersion() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"version": "1"}"#)

            let result = await fixture.run("set", "fontSize", "16")

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardError,
                "warning: the config file's version is not a valid version number, so it is read as version 1; "
                    + "set \"version\" to 1\n"
            )
            #expect(try fixture.storedValues()["version"] == .string("1"))
        }
    }

    @Test func setReplacingAnInvalidValueClearsItsWarning() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big"}"#)

            let result = await fixture.run("set", "fontSize", "18")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
        }
    }
}
