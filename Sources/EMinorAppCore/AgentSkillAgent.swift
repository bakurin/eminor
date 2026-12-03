#if os(macOS)
    /// A coding agent that reads `SKILL.md` skills from a user skills folder.
    public enum AgentSkillAgent: Equatable, Sendable {
        case claudeCode
        case codex
    }
#endif
