#if os(macOS)
    /// An action of the panel's action menu. An action with a shortcut shares it between the menu and the panel's key
    /// handling; the export actions have none.
    public enum PanelAction: CaseIterable, Sendable {
        case newNote
        case openNote
        case noteInfo
        case showInFinder
        case togglePreview
        case moveToTrash
        case openSettings
        case hidePanel
        case exportMarkdown
        case exportPDF

        public var shortcut: PanelShortcut? {
            switch self {
            case .newNote: .command("n")
            case .openNote: .command("p")
            case .noteInfo: .command("i")
            case .togglePreview: .command("e")
            case .moveToTrash: .control("x")
            case .openSettings: .command(",")
            case .hidePanel: .command("w")
            case .showInFinder, .exportMarkdown, .exportPDF: nil
            }
        }

        /// The action whose shortcut is ⌘ plus `commandKey`, or `nil` for any other key.
        public init?(commandKey: Character) {
            self.init(shortcut: .command(commandKey))
        }

        /// The action whose shortcut is ⌃ plus `controlKey`, or `nil` for any other key.
        public init?(controlKey: Character) {
            self.init(shortcut: .control(controlKey))
        }

        private init?(shortcut: PanelShortcut) {
            guard let action = Self.allCases.first(where: { $0.shortcut == shortcut }) else {
                return nil
            }
            self = action
        }
    }
#endif
