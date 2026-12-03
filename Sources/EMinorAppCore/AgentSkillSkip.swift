#if os(macOS)
    /// A target the installer left alone.
    public struct AgentSkillSkip: Equatable, Sendable {
        public let target: AgentSkillTarget
        public let reason: AgentSkillSkipReason

        public init(target: AgentSkillTarget, reason: AgentSkillSkipReason) {
            self.target = target
            self.reason = reason
        }
    }
#endif
