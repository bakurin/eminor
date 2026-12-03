#if os(macOS)
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct AgentSkillTargetTests {
        private static let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)

        struct TargetsCase: Sendable {
            let name: String
            let present: [String]
            let codexHome: String
            let expected: [AgentSkillAgent]
            let codexDestination: String?
        }

        static let targetsCases: [TargetsCase] = [
            TargetsCase(
                name: "claude only",
                present: ["/Users/alex/.claude"],
                codexHome: "/Users/alex/.codex",
                expected: [.claudeCode],
                codexDestination: nil
            ),
            TargetsCase(
                name: "codex only",
                present: ["/Users/alex/.codex"],
                codexHome: "/Users/alex/.codex",
                expected: [.codex],
                codexDestination: "/Users/alex/.agents/skills/eminor"
            ),
            TargetsCase(
                name: "both",
                present: ["/Users/alex/.claude", "/Users/alex/.codex"],
                codexHome: "/Users/alex/.codex",
                expected: [.claudeCode, .codex],
                codexDestination: "/Users/alex/.agents/skills/eminor"
            ),
            TargetsCase(
                name: "neither falls back to claude",
                present: [],
                codexHome: "/Users/alex/.codex",
                expected: [.claudeCode],
                codexDestination: nil
            ),
            TargetsCase(
                name: "custom codex home",
                present: ["/opt/codex"],
                codexHome: "/opt/codex",
                expected: [.codex],
                codexDestination: "/Users/alex/.agents/skills/eminor"
            ),
        ]

        @Test(arguments: targetsCases)
        func targetsFollowPresence(_ testCase: TargetsCase) {
            let present = Set(testCase.present)
            let targets = AgentSkillTarget.targets(
                homeDirectory: Self.home,
                codexHome: URL(filePath: testCase.codexHome, directoryHint: .isDirectory),
                isPresent: { present.contains($0.path) }
            )
            #expect(targets.map(\.agent) == testCase.expected)
            for target in targets {
                switch target.agent {
                case .claudeCode:
                    #expect(target.destination.path == "/Users/alex/.claude/skills/eminor")
                case .codex:
                    #expect(target.destination.path == testCase.codexDestination)
                }
            }
        }

        @Test(arguments: [
            (nil as String?, "/Users/alex/.codex"),
            ("", "/Users/alex/.codex"),
            ("relative/codex", "/Users/alex/.codex"),
            ("~/x", "/Users/alex/.codex"),
            ("/opt/codex", "/opt/codex"),
        ])
        func codexHomeUsesAbsoluteValuesOnly(value: String?, expected: String) {
            let url = AgentSkillTarget.codexHome(environmentValue: value, homeDirectory: Self.home)
            #expect(url.path == expected)
        }

        @Test(arguments: [
            ("/Users/alex/.claude/skills/eminor", "~/.claude/skills/eminor"),
            ("/opt/skills/eminor", "/opt/skills/eminor"),
            ("/Users/alexander/.claude/skills/eminor", "/Users/alexander/.claude/skills/eminor"),
            ("/Users/alex", "/Users/alex"),
        ])
        func displayPathAbbreviatesTheHomeDirectory(path: String, expected: String) {
            let target = AgentSkillTarget(
                agent: .claudeCode,
                destination: URL(filePath: path, directoryHint: .isDirectory)
            )
            #expect(target.displayPath(homeDirectory: Self.home) == expected)
        }
    }
#endif
