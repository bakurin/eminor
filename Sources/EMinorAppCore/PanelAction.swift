#if os(macOS)
    /// An action of the panel's action menu. Each has one shortcut, shared by the menu and the panel's key handling.
    public enum PanelAction: CaseIterable, Sendable {
        case newNote
        case openNote
        case moveToTrash
        case openSettings
        case hidePanel

        public var shortcut: PanelShortcut {
            switch self {
            case .newNote: .command("n")
            case .openNote: .command("p")
            case .moveToTrash: .commandDelete
            case .openSettings: .command(",")
            case .hidePanel: .command("w")
            }
        }

        /// The action whose shortcut is ⌘ plus `commandKey`
        ///
        /// Returns `nil` for any other key and for ⌘⌫, which the editor handles so that it keeps editing the
        /// switcher's fields.
        public init?(commandKey: Character) {
            guard
                let action = Self.allCases.first(where: { $0.shortcut == .command(commandKey) })
            else {
                return nil
            }
            self = action
        }
    }
#endif
