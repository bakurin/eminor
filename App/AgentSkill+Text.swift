import EMinorAppCore

extension AgentSkillAgent {
    var displayName: String {
        switch self {
        case .claudeCode:
            String(localized: "Claude Code")
        case .codex:
            String(localized: "Codex")
        }
    }
}

extension AgentSkillSkipReason {
    var text: String {
        switch self {
        case .foreignSkill:
            String(localized: "a different eminor skill is there and was left alone")
        case .writeFailed:
            String(localized: "the skill could not be written")
        }
    }
}

extension AgentSkillInstallError {
    var text: String {
        switch self {
        case .sourceMissing:
            String(localized: "This copy of E Minor does not contain the agent skill. Reinstall the app.")
        }
    }
}
