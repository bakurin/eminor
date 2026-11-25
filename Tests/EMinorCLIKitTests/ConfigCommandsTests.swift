import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigCommandsTests {
    struct Fixture {
        var harness: CLITestHarness

        var configURL: URL { ConfigStore(homeDirectory: harness.homeDirectory).fileURL }
        // Without the trailing `/`, as the config commands print paths
        var homePath: String { Self.path(of: harness.homeDirectory) }
        var currentPath: String { Self.path(of: harness.currentDirectory) }

        // A real home directory always exists; the config directories inside it are created by the first write
        init(root: URL) throws {
            harness = CLITestHarness(root: root)
            try FileManager.default.createDirectory(at: harness.homeDirectory, withIntermediateDirectories: true)
        }

        func writeConfig(_ text: String) throws {
            try FileManager.default.createDirectory(
                at: configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(text.utf8).write(to: configURL)
        }

        func configBytes() throws -> Data {
            try Data(contentsOf: configURL)
        }

        func configExists() -> Bool {
            FileManager.default.fileExists(atPath: configURL.path(percentEncoded: false))
        }

        func storedValues() throws -> [String: JSONValue] {
            try #require(try ConfigStore(homeDirectory: harness.homeDirectory).load()).values
        }

        func run(_ arguments: String...) async -> CLIRunResult {
            await harness.run(arguments: ["config"] + arguments)
        }

        private static func path(of directory: URL) -> String {
            let path = directory.path(percentEncoded: false)
            return path.hasSuffix("/") ? String(path.dropLast()) : path
        }
    }

    static let fileValues = """
        {
          "notesDir": "~/Notes/",
          "hotkey": "CMD+shift+space",
          "appearance": "dark",
          "fontSize": 20,
          "hideOnDeactivate": true,
          "editorFont": "proportional",
          "custom": "kept"
        }
        """

    static let invalidFontSizeWarning =
        "warning: the config file has an invalid fontSize, so its default is used; "
        + "fontSize must be a whole number from 10 to 32\n"

    // MARK: path

    @Test func pathPrintsTheConfigFileWithoutReadingIt() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig("not json")

            let result = await fixture.run("path")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, fixture.homePath + "/.config/eminor/config.json\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func pathAsJSON() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let result = await fixture.run("path", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object.count == 1)
            #expect(object["path"] as? String == fixture.homePath + "/.config/eminor/config.json")
        }
    }

    // MARK: list

    @Test func listShowsDefaultsWithoutAFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let result = await fixture.run("list")

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                notesDir    (default)
                hotkey  ctrl+opt+n  (default)
                appearance  system  (default)
                fontSize  14  (default)
                hideOnDeactivate  false  (default)
                editorFont  monospaced  (default)

                """
            )
            expectSameBytes(result.standardError, "")
            #expect(!fixture.configExists())
        }
    }

    @Test func listShowsFileValuesInTheFormConfigSetAccepts() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(Self.fileValues)

            let result = await fixture.run("list")

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                notesDir  \(fixture.homePath)/Notes  (file)
                hotkey  shift+cmd+space  (file)
                appearance  dark  (file)
                fontSize  20  (file)
                hideOnDeactivate  true  (file)
                editorFont  proportional  (file)

                """
            )
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func listShowsTheDefaultOfAnInvalidValueWithAWarning() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big", "hotkey": ""}"#)

            let result = await fixture.run("list")

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                notesDir    (default)
                hotkey    (file)
                appearance  system  (default)
                fontSize  14  (default)
                hideOnDeactivate  false  (default)
                editorFont  monospaced  (default)

                """
            )
            expectSameBytes(result.standardError, Self.invalidFontSizeWarning)
        }
    }

    @Test func listTakesNotesDirFromTheEnvironment() async throws {
        try await withTemporaryRoot { root in
            var fixture = try Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment/"]
            try fixture.writeConfig(#"{"notesDir": "/from/config", "fontSize": 12}"#)

            let result = await fixture.run("list")

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                notesDir  /from/environment  (env)
                hotkey  ctrl+opt+n  (default)
                appearance  system  (default)
                fontSize  12  (file)
                hideOnDeactivate  false  (default)
                editorFont  monospaced  (default)

                """
            )
        }
    }

    @Test(arguments: [("notes", "/notes"), ("/from/flag/", "/from/flag"), ("~", ""), (".", "")])
    func listTakesNotesDirFromTheFlag(path: String, expected: String) async throws {
        try await withTemporaryRoot { root in
            var fixture = try Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]
            let base =
                switch path {
                case "~": fixture.homePath
                case ".", "notes": fixture.currentPath
                default: ""
                }

            let result = await fixture.run("list", "--dir", path)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                notesDir  \(base + expected)  (flag)
                hotkey  ctrl+opt+n  (default)
                appearance  system  (default)
                fontSize  14  (default)
                hideOnDeactivate  false  (default)
                editorFont  monospaced  (default)

                """
            )
        }
    }

    @Test func listWithAnUnsupportedDirIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let text = await fixture.run("list", "--dir", "~user")
            let json = await fixture.run("list", "--dir", "~user", "--json")

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            #expect(text.standardError.hasPrefix("error: '~user' given by --dir is not a supported path"))
            #expect(json.exitCode == 1)
            let object = try #require(try json.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "invalid_argument")
        }
    }

    @Test func listAsJSONKeepsTheValueTypes() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": 20, "appearance": "light"}"#)

            let result = await fixture.run("list", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: [String: Any]])
            #expect(Set(object.keys) == Set(SettingKey.allCases.map(\.rawValue)))
            #expect(object["notesDir"]?["value"] is NSNull)
            #expect(object["notesDir"]?["source"] as? String == "default")
            #expect(object["hotkey"]?["value"] as? String == "ctrl+opt+n")
            #expect(object["appearance"]?["value"] as? String == "light")
            #expect(object["appearance"]?["source"] as? String == "file")
            #expect(object["fontSize"]?["value"] as? Int == 20)
            #expect(object["hideOnDeactivate"]?["value"] as? Bool == false)
            #expect(object["editorFont"]?["value"] as? String == "monospaced")
            #expect(object.values.allSatisfy { $0.count == 2 })
        }
    }

    @Test func listAsJSONWritesTheExactBytes() async throws {
        try await withTemporaryRoot { root in
            var fixture = try Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/notes"]

            let result = await fixture.run("list", "--json")

            expectSameBytes(
                result.standardOutput,
                """
                {
                  "appearance" : {
                    "source" : "default",
                    "value" : "system"
                  },
                  "editorFont" : {
                    "source" : "default",
                    "value" : "monospaced"
                  },
                  "fontSize" : {
                    "source" : "default",
                    "value" : 14
                  },
                  "hideOnDeactivate" : {
                    "source" : "default",
                    "value" : false
                  },
                  "hotkey" : {
                    "source" : "default",
                    "value" : "ctrl+opt+n"
                  },
                  "notesDir" : {
                    "source" : "env",
                    "value" : "/notes"
                  }
                }

                """
            )
        }
    }

    @Test(arguments: [false, true])
    func listFailsOnAnInvalidFile(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig("{")

            let result = await fixture.harness.run(
                arguments: ["config", "list", "--dir", "/notes"] + (isJSON ? ["--json"] : [])
            )

            #expect(result.exitCode == 1)
            if isJSON {
                let object = try #require(try result.decodedStandardOutput() as? [String: [String: Any]])
                #expect(object["error"]?["code"] as? String == "config_invalid")
            } else {
                expectSameBytes(result.standardOutput, "")
                #expect(result.standardError.hasPrefix("error: the config file is not valid JSON"))
            }
        }
    }

    // MARK: get

    @Test(arguments: [false, true])
    func getFailsOnAnInvalidFile(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig("{")

            let result = await fixture.harness.run(
                arguments: ["config", "get", "fontSize"] + (isJSON ? ["--json"] : [])
            )

            #expect(result.exitCode == 1)
            if isJSON {
                let object = try #require(try result.decodedStandardOutput() as? [String: [String: Any]])
                #expect(object["error"]?["code"] as? String == "config_invalid")
            } else {
                expectSameBytes(result.standardOutput, "")
                #expect(result.standardError.hasPrefix("error: the config file is not valid JSON"))
            }
        }
    }

    @Test(arguments: [
        ("notesDir", "/Notes"),
        ("hotkey", "shift+cmd+space"),
        ("appearance", "dark"),
        ("fontSize", "20"),
        ("hideOnDeactivate", "true"),
        ("editorFont", "proportional"),
    ])
    func getPrintsEachKeysTextForm(key: String, expected: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(Self.fileValues)

            let result = await fixture.run("get", key)

            #expect(result.exitCode == 0)
            let value = key == "notesDir" ? fixture.homePath + expected : expected
            expectSameBytes(result.standardOutput, value + "\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func getPrintsAnEmptyLineForAnUnsetNotesDir() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let result = await fixture.run("get", "notesDir")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "\n")
        }
    }

    @Test func getPrintsAnEmptyLineForADisabledHotkey() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"hotkey": ""}"#)

            let result = await fixture.run("get", "hotkey")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "\n")
        }
    }

    @Test func getKeepsAnAbsoluteNotesDirAndDropsItsTrailingSlash() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"notesDir": "/Users/someone/Notes/"}"#)

            let result = await fixture.run("get", "notesDir")

            expectSameBytes(result.standardOutput, "/Users/someone/Notes\n")
        }
    }

    @Test func getNotesDirFromTheFlagDoesNotReadTheFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig("{")

            let result = await fixture.run("get", "notesDir", "--dir", "/from/flag", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["key"] as? String == "notesDir")
            #expect(object["value"] as? String == "/from/flag")
            #expect(object["source"] as? String == "flag")
        }
    }

    @Test func getNotesDirFromTheEnvironment() async throws {
        try await withTemporaryRoot { root in
            var fixture = try Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "~/Work"]

            let result = await fixture.run("get", "notesDir", "--json")

            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? String == fixture.homePath + "/Work")
            #expect(object["source"] as? String == "env")
        }
    }

    @Test func getOtherKeysIgnoreTheOverrides() async throws {
        try await withTemporaryRoot { root in
            var fixture = try Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": ""]
            try fixture.writeConfig(#"{"fontSize": 16}"#)

            let result = await fixture.run("get", "fontSize", "--dir", "", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object.count == 3)
            #expect(object["key"] as? String == "fontSize")
            #expect(object["value"] as? Int == 16)
            #expect(object["source"] as? String == "file")
        }
    }

    @Test func getNotesDirWithAnEmptyFlagIsInvalid() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let result = await fixture.run("get", "notesDir", "--dir", "")

            #expect(result.exitCode == 1)
            #expect(result.standardError.hasPrefix("error: --dir needs a path"))
        }
    }

    @Test func getAsJSONKeepsTheValueTypes() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"hideOnDeactivate": true}"#)

            let hide = await fixture.run("get", "hideOnDeactivate", "--json")
            let notesDir = await fixture.run("get", "notesDir", "--json")

            let hideObject = try #require(try hide.decodedStandardOutput() as? [String: Any])
            #expect(hideObject["value"] as? Bool == true)
            #expect(hideObject["source"] as? String == "file")
            let notesDirObject = try #require(try notesDir.decodedStandardOutput() as? [String: Any])
            #expect(notesDirObject["value"] is NSNull)
            #expect(notesDirObject["source"] as? String == "default")
        }
    }

    @Test func getShowsTheDefaultOfAnInvalidValueWithAWarning() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": 14.5}"#)

            let result = await fixture.run("get", "fontSize", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, Self.invalidFontSizeWarning)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? Int == 14)
            #expect(object["source"] as? String == "default")
        }
    }

    @Test(arguments: [["get", "font"], ["set", "version", "1"], ["unset", "NotesDir"]])
    func unknownKeyIsInvalidAndListsTheKeys(arguments: [String]) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let text = await fixture.harness.run(arguments: ["config"] + arguments)
            let json = await fixture.harness.run(arguments: ["config"] + arguments + ["--json"])

            let message =
                "'\(arguments[1])' is not a setting; use one of notesDir, hotkey, appearance, fontSize, "
                + "hideOnDeactivate, editorFont"
            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "error: \(message)\n")
            #expect(json.exitCode == 1)
            let object = try #require(try json.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "invalid_argument")
            #expect(object["error"]?["message"] as? String == message)
            #expect(!fixture.configExists())
        }
    }

    // MARK: set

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
        ("editorFont", "proportional", .string("proportional")),
    ])
    func setStoresAValidValue(key: String, value: String, stored: JSONValue) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)

            _ = await fixture.run("set", "hotkey", value)
            let result = await fixture.run("get", "hotkey")

            expectSameBytes(result.standardOutput, canonical + "\n")
        }
    }

    @Test func setCreatesAMissingFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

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
        ("editorFont", "serif", "editorFont must be monospaced or proportional"),
        ("hotkey", "shift+n", Settings.rules(of: .hotkey)),
    ])
    func setRejectsAnInvalidValueAndLeavesTheFileUnchanged(key: String, value: String, rules: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)

            let result = await fixture.run("set", "fontSize", "huge")

            #expect(result.exitCode == 1)
            #expect(!fixture.configExists())
        }
    }

    @Test(arguments: [
        ("{", "the config file is not valid JSON"),
        ("[1]", "the config file does not hold a JSON object"),
        (#"{"version": 2, "fontSize": 12}"#, "the config file was written by a newer version of E Minor"),
    ])
    func setAndUnsetRefuseAnInvalidOrNewerFile(contents: String, message: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(contents)

            let set = await fixture.run("set", "fontSize", "16")
            let unset = await fixture.run("unset", "fontSize", "--json")

            #expect(set.exitCode == 1)
            #expect(set.standardError.hasPrefix("error: \(message)"))
            #expect(unset.exitCode == 1)
            let object = try #require(try unset.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "config_invalid")
            #expect(try fixture.configBytes() == Data(contents.utf8))
        }
    }

    @Test func setThroughADanglingSymbolicLinkIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)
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
            var fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)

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
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big"}"#)

            let result = await fixture.run("set", "appearance", "dark", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, Self.invalidFontSizeWarning)
            let values = try fixture.storedValues()
            #expect(values["fontSize"] == .string("big"))
            #expect(values["appearance"] == .string("dark"))
        }
    }

    @Test func setWarnsAboutAnInvalidVersion() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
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
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big"}"#)

            let result = await fixture.run("set", "fontSize", "18")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
        }
    }

    // MARK: unset

    @Test func unsetOfAMissingKeyCreatesNothing() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)

            let result = await fixture.run("unset", "fontSize", "--json")

            #expect(result.exitCode == 0)
            #expect(!fixture.configExists())
            let dotConfig = fixture.harness.homeDirectory.appending(path: ".config")
            #expect(!FileManager.default.fileExists(atPath: dotConfig.path(percentEncoded: false)))
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? Int == 14)
            #expect(object["source"] as? String == "default")
        }
    }

    @Test func unsetOfAMissingKeyLeavesAHandFormattedFileAsItIs() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            let original = "{ \"fontSize\":12 }"
            try fixture.writeConfig(original)

            let result = await fixture.run("unset", "hotkey")

            #expect(result.exitCode == 0)
            #expect(try fixture.configBytes() == Data(original.utf8))
        }
    }

    @Test func unsetRemovesTheKeyAndPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": 12, "custom": true}"#)

            let result = await fixture.run("unset", "fontSize")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            let values = try fixture.storedValues()
            #expect(values["fontSize"] == nil)
            #expect(values["custom"] == .bool(true))
        }
    }

    @Test func unsetReportsTheDefaultIgnoringOverrides() async throws {
        try await withTemporaryRoot { root in
            var fixture = try Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]
            try fixture.writeConfig(#"{"notesDir": "~/Notes"}"#)

            let result = await fixture.run("unset", "notesDir", "--dir", "/from/flag", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["key"] as? String == "notesDir")
            #expect(object["value"] is NSNull)
            #expect(object["source"] as? String == "default")
        }
    }

    @Test func unsetWarnsAboutAnotherKeysInvalidValue() async throws {
        try await withTemporaryRoot { root in
            let fixture = try Fixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big", "appearance": "dark"}"#)

            let result = await fixture.run("unset", "appearance")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, Self.invalidFontSizeWarning)
            #expect(try fixture.storedValues()["fontSize"] == .string("big"))
        }
    }
}
