#if os(macOS)
    /// What the global hotkey does to the panel.
    public enum PanelToggle: Equatable, Sendable {
        case show
        case focus
        case hide

        public static func action(isVisible: Bool, isKey: Bool) -> PanelToggle {
            guard isVisible else {
                return .show
            }
            return isKey ? .hide : .focus
        }
    }
#endif
