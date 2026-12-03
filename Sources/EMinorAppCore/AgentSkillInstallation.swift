#if os(macOS)
    import Foundation

    /// Installs the agent skill bundled in the app into the skills folders of the coding agents on this Mac.
    public struct AgentSkillInstallation: Sendable {
        /// The skill folder's location inside an app bundle
        public static let sourcePathInBundle = "Contents/Resources/Skills/eminor"

        private let installer: AgentSkillInstaller
        private let homeDirectory: URL
        private let codexHome: URL

        /// `codexHomeEnvironmentValue` is the raw `CODEX_HOME` value of the app's environment.
        public init(bundleURL: URL, homeDirectory: URL, codexHomeEnvironmentValue: String?, version: String) {
            installer = AgentSkillInstaller(
                sourceURL: bundleURL.appending(path: Self.sourcePathInBundle, directoryHint: .isDirectory),
                version: version
            )
            self.homeDirectory = homeDirectory
            codexHome = AgentSkillTarget.codexHome(
                environmentValue: codexHomeEnvironmentValue,
                homeDirectory: homeDirectory
            )
        }

        /// Installs the skill for every agent present; Claude Code alone when none is.
        ///
        /// File work runs off the calling actor.
        @concurrent
        public func run() async throws(AgentSkillInstallError) -> AgentSkillInstallReport {
            let targets = AgentSkillTarget.targets(homeDirectory: homeDirectory, codexHome: codexHome) { url in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
            return try installer.install(into: targets)
        }
    }
#endif
