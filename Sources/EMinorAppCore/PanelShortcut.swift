#if os(macOS)
    /// A keyboard shortcut of a panel action.
    public enum PanelShortcut: Equatable, Sendable {
        /// ⌘ plus the typed character, matched layout-aware
        case command(Character)
        /// ⇧⌘ plus the typed character, matched layout-aware
        case commandShift(Character)
        /// ⌥⌘ plus the typed character, matched layout-aware
        case commandOption(Character)
        /// ⌃ plus the typed character, matched layout-aware
        case control(Character)
    }
#endif
