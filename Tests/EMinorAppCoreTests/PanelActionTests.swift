#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct PanelActionTests {
        @Test(arguments: [
            (action: PanelAction.newNote, shortcut: PanelShortcut.command("n")),
            (action: PanelAction.openNote, shortcut: PanelShortcut.command("p")),
            (action: PanelAction.noteInfo, shortcut: PanelShortcut.command("i")),
            (action: PanelAction.togglePreview, shortcut: PanelShortcut.command("e")),
            (action: PanelAction.moveToTrash, shortcut: PanelShortcut.control("x")),
            (action: PanelAction.openSettings, shortcut: PanelShortcut.command(",")),
            (action: PanelAction.hidePanel, shortcut: PanelShortcut.command("w")),
        ])
        func shortcutOfEachAction(action: PanelAction, shortcut: PanelShortcut) {
            #expect(action.shortcut == shortcut)
        }

        private static let actionsWithoutShortcut: [PanelAction] = [.exportMarkdown, .exportPDF, .showInFinder]

        @Test(arguments: actionsWithoutShortcut)
        func actionsWithoutShortcutHaveNone(action: PanelAction) {
            #expect(action.shortcut == nil)
        }

        @Test(arguments: PanelAction.allCases)
        func shortcutMapsBackToItsAction(action: PanelAction) {
            switch action.shortcut {
            case .command(let key):
                #expect(PanelAction(commandKey: key) == action)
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
    }
#endif
