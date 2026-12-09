#if os(macOS)
    /// An action of the panel's action menu. An action with a shortcut shares it between the menu and the panel's key
    /// handling; the export actions have none.
    public enum PanelAction: CaseIterable, Sendable {
        case newNote
        case openNote
        case noteInfo
        case showInFinder
        case togglePreview
        case back
        case forward
        case togglePin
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
            case .back: .command("[")
            case .forward: .command("]")
            case .togglePin: .commandShift("p")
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

        /// The action whose shortcut is ⇧⌘ plus `commandShiftKey`, or `nil` for any other key.
        public init?(commandShiftKey: Character) {
            self.init(shortcut: .commandShift(commandShiftKey))
        }

        /// The action whose shortcut is ⌃ plus `controlKey`, or `nil` for any other key.
        public init?(controlKey: Character) {
            self.init(shortcut: .control(controlKey))
        }

        /// The action whose ⌘ shortcut character the layout cannot type without modifiers and sits at the key position
        /// `keyCode`, or `nil`. Only the bracket shortcuts have such a fallback; layouts that type `[` and `]` plainly
        /// are matched by character.
        @MainActor
        public init?(keyCode: UInt32, layout: some KeyboardLayout) {
            switch keyCode {
            case KeyCodes.leftBracket where layout.keyCode(typing: "[") == nil:
                self = .back
            case KeyCodes.rightBracket where layout.keyCode(typing: "]") == nil:
                self = .forward
            default:
                return nil
            }
        }

        /// Whether `keyCode` is a position ``init(keyCode:layout:)`` can match, so callers can skip reading the layout.
        public static func hasLayoutFallback(at keyCode: UInt32) -> Bool {
            keyCode == KeyCodes.leftBracket || keyCode == KeyCodes.rightBracket
        }

        private init?(shortcut: PanelShortcut) {
            guard let action = Self.allCases.first(where: { $0.shortcut == shortcut }) else {
                return nil
            }
            self = action
        }
    }
#endif
