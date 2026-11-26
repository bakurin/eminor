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
