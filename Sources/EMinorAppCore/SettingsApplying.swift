#if os(macOS)
    import EMinorCore
    import Foundation

    /// What the app does with settings that take effect outside `EMinorAppCore`.
    @MainActor
    public protocol SettingsApplying: AnyObject {
        func applyPanelSettings(_ settings: PanelSettings)

        /// Registers the global shortcut, or removes it for `nil`, and reports the menu warning for a problem.
        ///
        /// - Returns: Why the shortcut is not active, or `nil` when it is.
        func registerHotKey(_ shortcut: Shortcut?) -> MenuModel.HotKeyProblem?

        /// Switches the open notes folder; `nil` closes it.
        func switchNotesFolder(to directory: URL?) async -> FolderSwitch

        /// Whether the panel offers "Choose Notes Folder…".
        func setFolderChoiceAvailable(_ isAvailable: Bool)
    }
#endif
