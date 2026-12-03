#if os(macOS)
    import Foundation

    /// A skill folder the installer writes for one agent.
    public struct AgentSkillTarget: Equatable, Sendable {
        public let agent: AgentSkillAgent
        public let destination: URL

        public init(agent: AgentSkillAgent, destination: URL) {
            self.agent = agent
            self.destination = destination
        }

        /// The targets for the agents `isPresent` reports; Claude Code alone when no agent is present.
        ///
        /// `codexHome` only decides whether Codex is present: its skills folder is always `~/.agents/skills`.
        public static func targets(
            homeDirectory: URL,
            codexHome: URL,
            isPresent: (URL) -> Bool
        ) -> [AgentSkillTarget] {
            let claudeHome = homeDirectory.appending(path: ".claude", directoryHint: .isDirectory)
            var result: [AgentSkillTarget] = []
            if isPresent(claudeHome) {
                result.append(claudeTarget(homeDirectory: homeDirectory))
            }
            if isPresent(codexHome) {
                result.append(
                    AgentSkillTarget(
                        agent: .codex,
                        destination: homeDirectory.appending(path: ".agents/skills/eminor", directoryHint: .isDirectory)
                    )
                )
            }
            return result.isEmpty ? [claudeTarget(homeDirectory: homeDirectory)] : result
        }

        /// The Codex home for the raw `CODEX_HOME` value: used as is when absolute, `~/.codex` otherwise.
        ///
        /// Codex does not expand `~`, so a value starting with it counts as unset.
        public static func codexHome(environmentValue: String?, homeDirectory: URL) -> URL {
            if let environmentValue, environmentValue.hasPrefix("/") {
                return URL(filePath: environmentValue, directoryHint: .isDirectory)
            }
            return homeDirectory.appending(path: ".codex", directoryHint: .isDirectory)
        }

        /// The destination with the home directory shown as `~`; compared by path components, not by string prefix.
        public func displayPath(homeDirectory: URL) -> String {
            let homeComponents = homeDirectory.standardizedFileURL.pathComponents
            let components = destination.standardizedFileURL.pathComponents
            guard components.count > homeComponents.count, components.starts(with: homeComponents) else {
                return destination.path
            }
            return "~/" + components.dropFirst(homeComponents.count).joined(separator: "/")
        }

        private static func claudeTarget(homeDirectory: URL) -> AgentSkillTarget {
            AgentSkillTarget(
                agent: .claudeCode,
                destination: homeDirectory.appending(path: ".claude/skills/eminor", directoryHint: .isDirectory)
            )
        }
    }
#endif
