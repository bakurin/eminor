#if os(macOS)
    import Carbon.HIToolbox
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct PanelActionTests {
        @Test(arguments: [
            (action: PanelAction.newNote, shortcut: PanelShortcut.command("n")),
            (action: PanelAction.openNote, shortcut: PanelShortcut.command("p")),
            (action: PanelAction.noteInfo, shortcut: PanelShortcut.commandShift("i")),
            (action: PanelAction.toggleMarkdownMode, shortcut: PanelShortcut.commandShift("e")),
            (action: PanelAction.copyAsMarkdown, shortcut: PanelShortcut.commandShift("c")),
            (action: PanelAction.back, shortcut: PanelShortcut.command("[")),
            (action: PanelAction.forward, shortcut: PanelShortcut.command("]")),
            (action: PanelAction.togglePin, shortcut: PanelShortcut.commandShift("p")),
            (action: PanelAction.moveToTrash, shortcut: PanelShortcut.control("x")),
            (action: PanelAction.openSettings, shortcut: PanelShortcut.command(",")),
            (action: PanelAction.hidePanel, shortcut: PanelShortcut.command("w")),
            (action: PanelAction.format(.bold), shortcut: PanelShortcut.command("b")),
            (action: PanelAction.format(.italic), shortcut: PanelShortcut.command("i")),
            (action: PanelAction.format(.strikethrough), shortcut: PanelShortcut.commandShift("s")),
            (action: PanelAction.format(.inlineCode), shortcut: PanelShortcut.command("e")),
            (action: PanelAction.format(.link), shortcut: PanelShortcut.command("l")),
            (action: PanelAction.format(.toggleTask), shortcut: PanelShortcut.command("\r")),
            (action: PanelAction.format(.heading1), shortcut: PanelShortcut.commandOption("1")),
            (action: PanelAction.format(.heading2), shortcut: PanelShortcut.commandOption("2")),
            (action: PanelAction.format(.heading3), shortcut: PanelShortcut.commandOption("3")),
            (action: PanelAction.format(.numberedList), shortcut: PanelShortcut.commandShift("7")),
            (action: PanelAction.format(.bulletedList), shortcut: PanelShortcut.commandShift("8")),
            (action: PanelAction.format(.taskList), shortcut: PanelShortcut.commandShift("9")),
            (action: PanelAction.format(.quote), shortcut: PanelShortcut.commandShift("b")),
            (action: PanelAction.format(.codeBlock), shortcut: PanelShortcut.commandOption("c")),
        ])
        func shortcutOfEachAction(action: PanelAction, shortcut: PanelShortcut) {
            #expect(action.shortcut == shortcut)
        }

        private static let actionsWithoutShortcut: [PanelAction] = [
            .exportMarkdown, .exportPDF, .showInFinder, .toggleFormatBar,
        ]

        @Test(arguments: actionsWithoutShortcut)
        func actionsWithoutShortcutHaveNone(action: PanelAction) {
            #expect(action.shortcut == nil)
        }

        @Test(arguments: PanelAction.allCases)
        func shortcutMapsBackToItsAction(action: PanelAction) {
            switch action.shortcut {
            case .command(let key):
                #expect(PanelAction(commandKey: key) == action)
            case .commandShift(let key):
                #expect(PanelAction(commandShiftKey: key) == action)
            case .commandOption(let key):
                #expect(PanelAction(commandOptionKey: key) == action)
            case .control(let key):
                #expect(PanelAction(controlKey: key) == action)
            case nil:
                #expect(Self.actionsWithoutShortcut.contains(action))
            }
        }

        @Test(arguments: ["\u{8}", "\u{7f}"] as [Character])
        func deleteKeysMapToNoAction(key: Character) {
            #expect(PanelAction(commandKey: key) == nil)
            #expect(PanelAction(controlKey: key) == nil)
        }

        @Test
        func commandPStillOpensTheSwitcher() {
            #expect(PanelAction(commandKey: "p") == .openNote)
            #expect(PanelAction(commandShiftKey: "p") == .togglePin)
        }

        @Test(arguments: ["n", "k", "z", "P", "\u{43f}"] as [Character])
        func otherCommandShiftKeysMapToNoAction(key: Character) {
            #expect(PanelAction(commandShiftKey: key) == nil)
        }

        @Test
        func everyFormatCommandIsAnAction() {
            for command in FormatCommand.allCases {
                #expect(PanelAction.allCases.contains(.format(command)))
            }
            #expect(PanelAction.allCases.count == Set(PanelAction.allCases).count)
        }

        @Test(arguments: ["a", "d", "j", "4", "\u{43f}"] as [Character])
        func otherCommandOptionKeysMapToNoAction(key: Character) {
            #expect(PanelAction(commandOptionKey: key) == nil)
        }

        @Test(arguments: [
            (code: kVK_ANSI_7, action: PanelAction.format(.numberedList)),
            (code: kVK_ANSI_8, action: PanelAction.format(.bulletedList)),
            (code: kVK_ANSI_9, action: PanelAction.format(.taskList)),
        ])
        func commandShiftDigitsMatchByKeyCodeWhateverTheLayoutTypes(code: Int, action: PanelAction) {
            #expect(PanelAction(commandShiftKeyCode: UInt32(code)) == action)
        }

        @Test(arguments: [kVK_ANSI_1, kVK_ANSI_0, kVK_ANSI_A, kVK_ANSI_B, kVK_Return, kVK_ANSI_Comma])
        func otherKeyCodesAfterCommandShiftMapToNoAction(code: Int) {
            #expect(PanelAction(commandShiftKeyCode: UInt32(code)) == nil)
        }

        @Test
        func commandReturnIsTheTaskToggle() {
            #expect(PanelAction(commandKey: "\r") == .format(.toggleTask))
        }

        @Test(arguments: [
            (code: kVK_ANSI_1, digit: Character("1")),
            (code: kVK_ANSI_0, digit: Character("0")),
            (code: kVK_ANSI_9, digit: Character("9")),
        ])
        @MainActor
        func digitsMatchByPositionOnALayoutThatNeedsShiftForThem(code: Int, digit: Character) {
            #expect(PanelAction.digit(atKeyCode: UInt32(code), layout: FakeKeyboardLayout.azerty) == digit)
        }

        @Test
        @MainActor
        func digitsMatchByCharacterOnALayoutThatTypesThem() {
            let layout = FakeKeyboardLayout(keyCodes: ["1": UInt32(kVK_ANSI_1)])
            #expect(PanelAction.digit(atKeyCode: UInt32(kVK_ANSI_1), layout: layout) == nil)
        }

        @Test(arguments: [kVK_ANSI_A, kVK_ANSI_Comma, kVK_Return])
        @MainActor
        func nonDigitPositionsAreNotDigits(code: Int) {
            #expect(PanelAction.digit(atKeyCode: UInt32(code), layout: FakeKeyboardLayout.azerty) == nil)
        }

        @Test
        func commandXStaysCut() {
            #expect(PanelAction(commandKey: "x") == nil)
        }

        @Test
        func shortcutsAreUnique() {
            let shortcuts = PanelAction.allCases.compactMap(\.shortcut)
            for (index, shortcut) in shortcuts.enumerated() {
                #expect(!shortcuts[(index + 1)...].contains(shortcut))
            }
        }

        @Test(arguments: ["k", "t", "z", "N", "W", "\u{43f}"] as [Character])
        func otherKeysMapToNoAction(key: Character) {
            #expect(PanelAction(commandKey: key) == nil)
        }

        // The editor keeps the text system's ⌃ bindings: ⌃A, ⌃E, ⌃K, ⌃N, ⌃P and the rest
        @Test(arguments: ["a", "e", "k", "n", "p", "d", "h", "t", "X"] as [Character])
        func otherControlKeysMapToNoAction(key: Character) {
            #expect(PanelAction(controlKey: key) == nil)
        }

        @Test(arguments: [
            (code: kVK_ANSI_LeftBracket, action: PanelAction.back),
            (code: kVK_ANSI_RightBracket, action: PanelAction.forward),
        ])
        @MainActor
        func bracketPositionsMatchOnALayoutWithoutBrackets(code: Int, action: PanelAction) {
            let layout = FakeKeyboardLayout.azerty
            #expect(PanelAction(keyCode: UInt32(code), layout: layout) == action)
        }

        @Test(arguments: [kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket])
        @MainActor
        func bracketPositionsMatchNothingWhenTheLayoutTypesBrackets(code: Int) {
            let layout = FakeKeyboardLayout(keyCodes: ["[": 99, "]": 98])
            #expect(PanelAction(keyCode: UInt32(code), layout: layout) == nil)
        }

        @Test
        @MainActor
        func bracketKeyMatchesOnlyForItsOwnCharacter() {
            let layout = FakeKeyboardLayout(keyCodes: ["[": 99])
            #expect(PanelAction(keyCode: UInt32(kVK_ANSI_RightBracket), layout: layout) == .forward)
            #expect(PanelAction(keyCode: UInt32(kVK_ANSI_LeftBracket), layout: layout) == nil)
        }

        @Test(arguments: [kVK_ANSI_A, kVK_ANSI_N, kVK_ANSI_Comma, kVK_Return, kVK_ANSI_Minus])
        @MainActor
        func otherKeyCodesMapToNoAction(code: Int) {
            #expect(PanelAction(keyCode: UInt32(code), layout: FakeKeyboardLayout.azerty) == nil)
        }

        @Test
        func hotKeyPositionsExcludeBrackets() {
            #expect(KeyCodes.usPosition(of: "[") == nil)
            #expect(KeyCodes.usPosition(of: "]") == nil)
        }
    }
#endif
