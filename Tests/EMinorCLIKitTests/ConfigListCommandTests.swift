import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigListCommandTests {
    @Test func listShowsDefaultsWithoutAFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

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
                textFont  proportional  (default)
                codeFont  monospaced  (default)
                alwaysOnTop  true  (default)
                inactiveOpacity  100  (default)
                hideScrollBars  true  (default)
                openNotesIn  visual  (default)
                formatBar  false  (default)

                """
            )
            expectSameBytes(result.standardError, "")
            #expect(!fixture.configExists())
        }
    }

    @Test func listShowsFileValuesInTheFormConfigSetAccepts() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(ConfigFixture.fileValues)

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
                textFont  monospaced  (file)
                codeFont  Menlo  (file)
                alwaysOnTop  false  (file)
                inactiveOpacity  60  (file)
                hideScrollBars  false  (file)
                openNotesIn  markdown  (file)
                formatBar  true  (file)

                """
            )
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func listShowsTheDefaultOfAnInvalidValueWithAWarning() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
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
                textFont  proportional  (default)
                codeFont  monospaced  (default)
                alwaysOnTop  true  (default)
                inactiveOpacity  100  (default)
                hideScrollBars  true  (default)
                openNotesIn  visual  (default)
                formatBar  false  (default)

                """
            )
            expectSameBytes(result.standardError, ConfigFixture.invalidFontSizeWarning)
        }
    }

    @Test func listTakesNotesDirFromTheEnvironment() async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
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
                textFont  proportional  (default)
                codeFont  monospaced  (default)
                alwaysOnTop  true  (default)
                inactiveOpacity  100  (default)
                hideScrollBars  true  (default)
                openNotesIn  visual  (default)
                formatBar  false  (default)

                """
            )
        }
    }

    @Test(arguments: [("notes", "/notes"), ("/from/flag/", "/from/flag"), ("~", ""), (".", "")])
    func listTakesNotesDirFromTheFlag(path: String, expected: String) async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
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
                textFont  proportional  (default)
                codeFont  monospaced  (default)
                alwaysOnTop  true  (default)
                inactiveOpacity  100  (default)
                hideScrollBars  true  (default)
                openNotesIn  visual  (default)
                formatBar  false  (default)

                """
            )
        }
    }

    @Test func listWithAnUnsupportedDirIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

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
            let fixture = try ConfigFixture(root: root)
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
            #expect(object["textFont"]?["value"] as? String == "proportional")
            #expect(object["codeFont"]?["value"] as? String == "monospaced")
            #expect(object["alwaysOnTop"]?["value"] as? Bool == true)
            #expect(object["inactiveOpacity"]?["value"] as? Int == 100)
            #expect(object["hideScrollBars"]?["value"] as? Bool == true)
            #expect(object["openNotesIn"]?["value"] as? String == "visual")
            #expect(object["formatBar"]?["value"] as? Bool == false)
            #expect(object["formatBar"]?["source"] as? String == "default")
            #expect(object.values.allSatisfy { $0.count == 2 })
        }
    }

    @Test func listReportsAFontFamilyNameAsAFileValueInTextAndJSON() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"textFont": "JetBrains Mono", "codeFont": "Fira Code"}"#)

            let text = await fixture.run("list")
            let json = await fixture.run("list", "--json")

            #expect(text.exitCode == 0)
            #expect(text.standardOutput.contains("textFont  JetBrains Mono  (file)\n"))
            #expect(text.standardOutput.contains("codeFont  Fira Code  (file)\n"))
            expectSameBytes(text.standardError, "")
            #expect(json.exitCode == 0)
            let object = try #require(try json.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["textFont"]?["value"] as? String == "JetBrains Mono")
            #expect(object["textFont"]?["source"] as? String == "file")
            #expect(object["codeFont"]?["value"] as? String == "Fira Code")
            #expect(object["codeFont"]?["source"] as? String == "file")
        }
    }

    @Test func listAsJSONWritesTheExactBytes() async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/notes"]

            let result = await fixture.run("list", "--json")

            expectSameBytes(
                result.standardOutput,
                """
                {
                  "alwaysOnTop" : {
                    "source" : "default",
                    "value" : true
                  },
                  "appearance" : {
                    "source" : "default",
                    "value" : "system"
                  },
                  "codeFont" : {
                    "source" : "default",
                    "value" : "monospaced"
                  },
                  "fontSize" : {
                    "source" : "default",
                    "value" : 14
                  },
                  "formatBar" : {
                    "source" : "default",
                    "value" : false
                  },
                  "hideOnDeactivate" : {
                    "source" : "default",
                    "value" : false
                  },
                  "hideScrollBars" : {
                    "source" : "default",
                    "value" : true
                  },
                  "hotkey" : {
                    "source" : "default",
                    "value" : "ctrl+opt+n"
                  },
                  "inactiveOpacity" : {
                    "source" : "default",
                    "value" : 100
                  },
                  "notesDir" : {
                    "source" : "env",
                    "value" : "/notes"
                  },
                  "openNotesIn" : {
                    "source" : "default",
                    "value" : "visual"
                  },
                  "textFont" : {
                    "source" : "default",
                    "value" : "proportional"
                  }
                }

                """
            )
        }
    }

    @Test(arguments: [false, true])
    func listFailsOnAnInvalidFile(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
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
}
