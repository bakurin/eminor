#if os(macOS)
    /// What the global hotkey does to the panel.
    public enum PanelToggle: Equatable, Sendable {
        case show
        case focus
        case hide

        /// The panel is hidden while its action menu is open, whatever the key state during menu tracking
        public static func action(isVisible: Bool, isKey: Bool, isActionMenuOpen: Bool) -> PanelToggle {
            guard isVisible else {
                return .show
            }
            return isKey || isActionMenuOpen ? .hide : .focus
        }
    }
#endif
