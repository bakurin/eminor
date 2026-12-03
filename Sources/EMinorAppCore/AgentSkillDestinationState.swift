#if os(macOS)
    /// What occupies the place an agent skill is installed at.
    enum AgentSkillDestinationState: Equatable {
        case absent
        case ours
        case foreign
    }
#endif
