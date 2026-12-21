#if os(macOS)
    import EMinorCore

    /// An action of the panel's action menu. An action with a shortcut shares it between the menu and the panel's key
    /// handling; the export actions have none.
    public enum PanelAction: CaseIterable, Equatable, Hashable, Sendable {
        case newNote
        case openNote
        case noteInfo
        case showInFinder
        case toggleMarkdownMode
        case back
        case forward
        case togglePin
        case moveToTrash
        case openSettings
        case hidePanel
        case exportMarkdown
        case exportPDF
        case copyAsMarkdown
        case toggleFormatBar
        case format(FormatCommand)

        public static let allCases: [PanelAction] =
            [
                .newNote, .openNote, .noteInfo, .showInFinder, .toggleMarkdownMode, .back, .forward, .togglePin,
                .moveToTrash, .openSettings, .hidePanel, .exportMarkdown, .exportPDF, .copyAsMarkdown,
                .toggleFormatBar,
            ] + FormatCommand.allCases.map { .format($0) }

        public var shortcut: PanelShortcut? {
            switch self {
            case .newNote: .command("n")
            case .openNote: .command("p")
            case .noteInfo: .commandShift("i")
            case .toggleMarkdownMode: .commandShift("e")
            case .copyAsMarkdown: .commandShift("c")
            case .back: .command("[")
            case .forward: .command("]")
            case .togglePin: .commandShift("p")
            case .moveToTrash: .control("x")
            case .openSettings: .command(",")
            case .hidePanel: .command("w")
            case .format(let command): command.shortcut
            case .showInFinder, .exportMarkdown, .exportPDF, .toggleFormatBar: nil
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

        /// The action whose shortcut is ⇧⌘ plus the digit at the US position of the key `commandShiftKeyCode`, whatever
        /// the layout types there, or `nil`. `⇧7` types different characters on different layouts, so these shortcuts
        /// are matched by position.
        public init?(commandShiftKeyCode keyCode: UInt32) {
            guard let character = KeyCodes.ansiCharacter(forKeyCode: keyCode), Self.digits.contains(character) else {
                return nil
            }
            self.init(shortcut: .commandShift(character))
        }

        /// The action whose shortcut is ⌥⌘ plus `commandOptionKey`, or `nil` for any other key.
        public init?(commandOptionKey: Character) {
            self.init(shortcut: .commandOption(commandOptionKey))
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

        private static let digits: [Character] = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]

        /// The digit a shortcut means when the layout cannot type it without modifiers and the key at `keyCode` is the
        /// digit's position on the US layout, or `nil`. French layouts type digits only with Shift, so a digit
        /// shortcut is matched by position there.
        @MainActor
        public static func digit(atKeyCode keyCode: UInt32, layout: some KeyboardLayout) -> Character? {
            Self.digits.first { digit in
                KeyCodes.usPosition(of: digit) == keyCode && layout.keyCode(typing: digit) == nil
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

    extension FormatCommand {
        fileprivate var shortcut: PanelShortcut {
            switch self {
            case .bold: .command("b")
            case .italic: .command("i")
            case .strikethrough: .commandShift("s")
            case .inlineCode: .command("e")
            case .link: .command("l")
            case .heading1: .commandOption("1")
            case .heading2: .commandOption("2")
            case .heading3: .commandOption("3")
            case .numberedList: .commandShift("7")
            case .bulletedList: .commandShift("8")
            case .taskList: .commandShift("9")
            case .quote: .commandShift("b")
            case .codeBlock: .commandOption("c")
            case .toggleTask: .command("\r")
            }
        }
    }
#endif
