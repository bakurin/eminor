#if os(macOS)
    /// Why a target was left without the skill.
    public enum AgentSkillSkipReason: Equatable, Sendable {
        /// Something that is not this app's skill occupies the destination and was left untouched.
        case foreignSkill
        /// The skill could not be written; an existing copy is unchanged.
        case writeFailed
    }
#endif
