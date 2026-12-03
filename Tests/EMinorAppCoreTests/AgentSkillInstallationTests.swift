#if os(macOS)
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct AgentSkillInstallationTests {
        private struct Fixture {
            let home: URL
            let bundle: URL

            init(root: URL, homeFolders: [String], bundlesSkill: Bool = true) throws {
                home = root.appending(path: "home", directoryHint: .isDirectory)
                bundle = root.appending(path: "Applications/EMinor.app", directoryHint: .isDirectory)
                let fileManager = FileManager.default
                try fileManager.createDirectory(at: home, withIntermediateDirectories: true)
                for folder in homeFolders {
                    try fileManager.createDirectory(
                        at: home.appending(path: folder, directoryHint: .isDirectory),
                        withIntermediateDirectories: true
                    )
                }
                let source = bundle.appending(
                    path: AgentSkillInstallation.sourcePathInBundle,
                    directoryHint: .isDirectory
                )
                try fileManager.createDirectory(
                    at: bundlesSkill ? source : bundle,
                    withIntermediateDirectories: true
                )
                if bundlesSkill {
                    try Data("---\nname: eminor\n---\nBody\n".utf8).write(to: source.appending(path: "SKILL.md"))
                    try Data("reference\n".utf8).write(to: source.appending(path: "reference.md"))
                }
            }

            func installation(codexHome: String? = nil) -> AgentSkillInstallation {
                AgentSkillInstallation(
                    bundleURL: bundle,
                    homeDirectory: home,
                    codexHomeEnvironmentValue: codexHome,
                    version: "1.2.3"
                )
            }

            func exists(_ relativePath: String) -> Bool {
                FileManager.default.fileExists(atPath: home.appending(path: relativePath).path)
            }
        }

        private struct Scenario: Sendable, CustomTestStringConvertible {
            let name: String
            let homeFolders: [String]
            let claudeInstalled: Bool
            let codexInstalled: Bool

            var testDescription: String { name }
        }

        @Test(
            arguments: [
                Scenario(name: "claude", homeFolders: [".claude"], claudeInstalled: true, codexInstalled: false),
                Scenario(name: "codex", homeFolders: [".codex"], claudeInstalled: false, codexInstalled: true),
                Scenario(
                    name: "both",
                    homeFolders: [".claude", ".codex"],
                    claudeInstalled: true,
                    codexInstalled: true
                ),
                Scenario(name: "neither", homeFolders: [], claudeInstalled: true, codexInstalled: false),
            ]
        )
        private func installsIntoThePresentAgents(scenario: Scenario) async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root, homeFolders: scenario.homeFolders)

                let report = try await fixture.installation().run()

                #expect(report.skipped.isEmpty)
                #expect(fixture.exists(".claude/skills/eminor/SKILL.md") == scenario.claudeInstalled)
                #expect(fixture.exists(".agents/skills/eminor/reference.md") == scenario.codexInstalled)
                #expect(
                    report.installed.count == (scenario.claudeInstalled ? 1 : 0) + (scenario.codexInstalled ? 1 : 0)
                )
            }
        }

        @Test func detectsCodexThroughAnAbsoluteCodexHome() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root, homeFolders: [])
                let codexHome = root.appending(path: "custom-codex", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: codexHome, withIntermediateDirectories: true)

                let report = try await fixture.installation(codexHome: codexHome.path).run()

                #expect(report.installed.map(\.agent) == [.codex])
                #expect(fixture.exists(".agents/skills/eminor/SKILL.md"))
            }
        }

        @Test func reinstallingReplacesTheCopyAndStaysMarked() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root, homeFolders: [".claude"])

                _ = try await fixture.installation().run()
                let report = try await fixture.installation().run()

                #expect(report.skipped.isEmpty)
                #expect(report.installed.count == 1)
                let text = try String(
                    contentsOf: fixture.home.appending(path: ".claude/skills/eminor/SKILL.md"),
                    encoding: .utf8
                )
                #expect(AgentSkillMarker.isMarked(text))
            }
        }

        @Test func skipsAForeignDestination() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root, homeFolders: [".claude/skills/eminor"])
                let foreign = fixture.home.appending(path: ".claude/skills/eminor/SKILL.md")
                try Data("mine\n".utf8).write(to: foreign)

                let report = try await fixture.installation().run()

                #expect(report.skipped.map(\.reason) == [.foreignSkill])
                #expect(try Data(contentsOf: foreign) == Data("mine\n".utf8))
            }
        }

        @Test func throwsWhenTheBundleHasNoSkill() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root, homeFolders: [".claude"], bundlesSkill: false)

                await #expect(throws: AgentSkillInstallError.sourceMissing) {
                    try await fixture.installation().run()
                }
            }
        }
    }
#endif
