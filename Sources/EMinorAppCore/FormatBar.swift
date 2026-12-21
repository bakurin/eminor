#if os(macOS)
    import EMinorCore

    /// The buttons of the format bar and the states they show.
    public enum FormatBar {
        /// A button of the bar, in the order the bar shows them.
        public enum Button: CaseIterable, Hashable, Sendable {
            case headingMenu
            case bold
            case italic
            case strikethrough
            case inlineCode
            case link
            case bulletedList
            case numberedList
            case taskList
            case quote
            case codeBlock

            /// The commands the button runs or, for the heading menu, offers.
            public var commands: [FormatCommand] {
                switch self {
                case .headingMenu: [.heading1, .heading2, .heading3]
                case .bold: [.bold]
                case .italic: [.italic]
                case .strikethrough: [.strikethrough]
                case .inlineCode: [.inlineCode]
                case .link: [.link]
                case .bulletedList: [.bulletedList]
                case .numberedList: [.numberedList]
                case .taskList: [.taskList]
                case .quote: [.quote]
                case .codeBlock: [.codeBlock]
                }
            }
        }

        /// What each button shows.
        public struct State: Equatable, Sendable {
            public let pressedButtons: Set<Button>
            public let headingLevel: Int?
            public let enabledButtons: Set<Button>

            public init(pressedButtons: Set<Button> = [], headingLevel: Int? = nil, enabledButtons: Set<Button> = []) {
                self.pressedButtons = pressedButtons
                self.headingLevel = headingLevel
                self.enabledButtons = enabledButtons
            }

            /// The state for `formatState`; while it is not current, the pressed buttons and the heading level of
            /// `previous` stay and every button is enabled.
            public init(formatState: FormatState, previous: State?) {
                guard formatState.isCurrent else {
                    self.init(
                        pressedButtons: previous?.pressedButtons ?? [],
                        headingLevel: previous?.headingLevel,
                        enabledButtons: Set(Button.allCases)
                    )
                    return
                }
                let pressed = Button.allCases.filter { button in
                    button.commands.contains { formatState.commands.contains($0) }
                }
                let enabled = Button.allCases.filter { button in
                    button.commands.contains { formatState.availableCommands.contains($0) }
                }
                let level = Button.headingMenu.commands.firstIndex { formatState.commands.contains($0) }.map { $0 + 1 }
                self.init(pressedButtons: Set(pressed), headingLevel: level, enabledButtons: Set(enabled))
            }
        }
    }
#endif
