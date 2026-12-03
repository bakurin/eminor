#if os(macOS)
    /// The outcome of an installation, per target.
    public struct AgentSkillInstallReport: Equatable, Sendable {
        public let installed: [AgentSkillTarget]
        public let skipped: [AgentSkillSkip]

        /// Whether any target was skipped. Targets are never empty, so nothing installed implies something skipped.
        public var needsAttention: Bool { !skipped.isEmpty }

        public init(installed: [AgentSkillTarget], skipped: [AgentSkillSkip]) {
            self.installed = installed
            self.skipped = skipped
        }
    }
#endif
