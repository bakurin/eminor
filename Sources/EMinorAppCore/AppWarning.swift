#if os(macOS)
    import EMinorCore
    import EMinorCoreApple

    /// A problem the menu reports as a warning item. The app turns each case into localized text.
    public enum AppWarning: Equatable, Sendable {
        /// Another app holds the shortcut, or the system refused to register it.
        case hotkeyUnavailable(Shortcut)
        /// macOS refuses shortcuts whose only modifiers are Option or Option and Shift.
        case hotkeyOptionOnly(Shortcut)
        case settings(SettingsWarning)
        /// `config.json` cannot be read as a document, so every setting has its default.
        case configInvalid
        case controlServer(ControlServerError)
        /// The index holds `count` conflict notes; the menu offers to list them.
        case conflictNotes(count: Int)
    }
#endif
