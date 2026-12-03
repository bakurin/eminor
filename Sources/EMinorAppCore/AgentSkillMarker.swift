#if os(macOS)
    /// The line that marks an installed `SKILL.md` as written by this app.
    enum AgentSkillMarker {
        static let prefix = "<!-- eminor-skill "

        /// The skill with the marker as its last line.
        static func marked(_ skill: String, version: String) -> String {
            let separator = skill.last?.isNewline == true ? "" : "\n"
            return skill + separator + prefix + version + " -->\n"
        }

        /// Whether the last non-blank line starts with the marker.
        static func isMarked(_ skill: String) -> Bool {
            var end = skill.endIndex
            while end > skill.startIndex {
                let previous = skill.index(before: end)
                guard skill[previous].isWhitespace else { break }
                end = previous
            }
            let trimmed = skill[..<end]
            let lastLineStart = trimmed.lastIndex(where: \.isNewline).map { trimmed.index(after: $0) }
            return trimmed[(lastLineStart ?? trimmed.startIndex)...].hasPrefix(prefix)
        }
    }
#endif
