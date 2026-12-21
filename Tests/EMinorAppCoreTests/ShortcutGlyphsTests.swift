#if os(macOS)
    import EMinorAppCore
    import EMinorCore
    import Testing

    struct ShortcutGlyphsTests {
        @Test(
            arguments: [
                ("ctrl+opt+n", "⌃⌥N"),
                ("cmd+shift+opt+ctrl+a", "⌃⌥⇧⌘A"),
                ("cmd+5", "⌘5"),
                ("ctrl+f13", "⌃F13"),
                ("opt+space", "⌥␣"),
                ("cmd+return", "⌘↩"),
                ("ctrl+tab", "⌃⇥"),
                ("cmd+escape", "⌘⎋"),
                ("cmd+up", "⌘↑"),
                ("cmd+down", "⌘↓"),
                ("cmd+left", "⌘←"),
                ("cmd+right", "⌘→"),
            ]
        )
        func rendersModifiersInOrderThenKey(text: String, expected: String) throws {
            let shortcut = try #require(Shortcut(parsing: text))
            #expect(ShortcutGlyphs.string(for: shortcut) == expected)
        }
    }
#endif

#if os(macOS)
    extension ShortcutGlyphsTests {
        @Test(
            arguments: [
                (FormatCommand.heading1, "⌥⌘1"),
                (.numberedList, "⇧⌘7"),
                (.bold, "⌘B"),
                (.strikethrough, "⇧⌘S"),
                (.codeBlock, "⌥⌘C"),
                (.toggleTask, "⌘↩"),
            ]
        )
        func formatCommandShortcutsMapToGlyphs(command: FormatCommand, expected: String) throws {
            let panelShortcut = try #require(PanelAction.format(command).shortcut)
            let shortcut = try #require(Shortcut(panelShortcut))
            #expect(ShortcutGlyphs.string(for: shortcut) == expected)
        }

        @Test func everyFormatCommandShortcutMaps() {
            for command in FormatCommand.allCases {
                let panelShortcut = PanelAction.format(command).shortcut
                #expect(panelShortcut.flatMap { Shortcut($0) } != nil)
            }
        }

        @Test(arguments: [PanelShortcut.command(","), .command("["), .command("]"), .control("-")])
        func punctuationShortcutGivesNil(panelShortcut: PanelShortcut) {
            #expect(Shortcut(panelShortcut) == nil)
        }

        @Test func controlShortcutMaps() throws {
            let shortcut = try #require(Shortcut(PanelShortcut.control("x")))
            #expect(ShortcutGlyphs.string(for: shortcut) == "⌃X")
        }
    }
#endif
