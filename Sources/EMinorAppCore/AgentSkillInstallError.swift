#if os(macOS)
    /// Why the agent skill could not be installed at all.
    public enum AgentSkillInstallError: Error, Equatable, Sendable {
        /// The bundled skill folder is missing, a file in it is unreadable, or its `SKILL.md` is not valid UTF-8.
        case sourceMissing
    }
#endif
