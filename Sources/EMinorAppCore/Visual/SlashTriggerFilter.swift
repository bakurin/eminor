#if os(macOS)
    import EMinorCore
    import Foundation

    /// A cheap check on the editor's bridged string that decides whether a typed `/` is worth the core's reading of the
    /// text. It only rules work out, so a `true` answer never means that the menu opens.
    public enum SlashTriggerFilter {
        /// Whether the character at `offset` is a `/` at a line's start or after a space, a tab or a `>`.
        public static func mayOpen(slashAt offset: Int, text: NSString) -> Bool {
            guard offset >= 0, offset < text.length, text.character(at: offset) == SlashTrigger.slash else {
                return false
            }
            guard offset > 0 else {
                return true
            }
            return allowedBefore.contains(text.character(at: offset - 1))
        }

        // A `>` may end a quote's markers, which only `SlashTrigger.opens` can tell from other text
        private static let allowedBefore: [unichar] = [0x20, 0x09, 0x3E, 0x0A, 0x0D]
    }
#endif
