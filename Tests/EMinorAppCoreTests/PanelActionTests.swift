#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct PanelActionTests {
        @Test(arguments: [
            (action: PanelAction.newNote, shortcut: PanelShortcut.command("n")),
            (action: PanelAction.openNote, shortcut: PanelShortcut.command("p")),
            (action: PanelAction.moveToTrash, shortcut: PanelShortcut.commandDelete),
            (action: PanelAction.openSettings, shortcut: PanelShortcut.command(",")),
            (action: PanelAction.hidePanel, shortcut: PanelShortcut.command("w")),
        ])
        func shortcutOfEachAction(action: PanelAction, shortcut: PanelShortcut) {
            #expect(action.shortcut == shortcut)
        }

        @Test(arguments: PanelAction.allCases.filter { $0 != .moveToTrash })
        func commandShortcutMapsBackToItsAction(action: PanelAction) throws {
            guard case .command(let key) = action.shortcut else {
                Issue.record("\(action) has no plain command shortcut")
                return
            }
            #expect(PanelAction(commandKey: key) == action)
        }

        @Test(arguments: ["\u{8}", "\u{7f}"] as [Character])
        func deleteKeysMapToNoAction(key: Character) {
            #expect(PanelAction(commandKey: key) == nil)
        }

        @Test
        func shortcutsAreUnique() {
            let shortcuts = PanelAction.allCases.map(\.shortcut)
            for (index, shortcut) in shortcuts.enumerated() {
                #expect(!shortcuts[(index + 1)...].contains(shortcut))
            }
        }

        @Test(arguments: ["k", "t", "z", "N", "W", "\u{43f}"] as [Character])
        func otherKeysMapToNoAction(key: Character) {
            #expect(PanelAction(commandKey: key) == nil)
        }
    }
#endif
