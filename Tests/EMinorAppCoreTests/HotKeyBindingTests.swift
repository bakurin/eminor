#if os(macOS)
    import Carbon.HIToolbox
    import EMinorAppCore
    import EMinorCore
    import Testing

    @MainActor
    struct HotKeyBindingTests {
        private func binding(
            _ text: String,
            layout: FakeKeyboardLayout = .empty
        ) throws -> HotKeyBinding {
            let shortcut = try #require(Shortcut(parsing: text))
            return try HotKeyBinding(shortcut: shortcut, layout: layout)
        }

        @Test(
            arguments: [
                ("ctrl+n", controlKey),
                ("cmd+n", cmdKey),
                ("ctrl+opt+n", controlKey | optionKey),
                ("cmd+shift+n", cmdKey | shiftKey),
                ("ctrl+opt+shift+cmd+n", controlKey | optionKey | shiftKey | cmdKey),
            ]
        )
        func mapsModifiersToCarbonMasks(text: String, mask: Int) throws {
            #expect(try binding(text).modifiers == UInt32(mask))
        }

        @Test
        func letterUsesTheLayoutsKeyCode() throws {
            let qwertz = FakeKeyboardLayout(keyCodes: ["z": UInt32(kVK_ANSI_Y), "y": UInt32(kVK_ANSI_Z)])
            #expect(try binding("ctrl+opt+z", layout: qwertz).keyCode == UInt32(kVK_ANSI_Y))
            #expect(try binding("ctrl+opt+y", layout: qwertz).keyCode == UInt32(kVK_ANSI_Z))
        }

        @Test
        func digitUsesTheLayoutsKeyCode() throws {
            let layout = FakeKeyboardLayout(keyCodes: ["5": 99])
            #expect(try binding("ctrl+5", layout: layout).keyCode == 99)
        }

        @Test
        func letterMissingFromTheLayoutFallsBackToAnsi() throws {
            #expect(try binding("ctrl+opt+n").keyCode == UInt32(kVK_ANSI_N))
            #expect(try binding("ctrl+5").keyCode == UInt32(kVK_ANSI_5))
        }

        @Test(
            arguments: [
                ("ctrl+f1", kVK_F1),
                ("ctrl+f12", kVK_F12),
                ("ctrl+f13", kVK_F13),
                ("ctrl+f20", kVK_F20),
                ("ctrl+space", kVK_Space),
                ("ctrl+return", kVK_Return),
                ("ctrl+tab", kVK_Tab),
                ("ctrl+escape", kVK_Escape),
                ("ctrl+up", kVK_UpArrow),
                ("ctrl+down", kVK_DownArrow),
                ("ctrl+left", kVK_LeftArrow),
                ("ctrl+right", kVK_RightArrow),
            ]
        )
        func fixedKeysIgnoreTheLayout(text: String, code: Int) throws {
            let layout = FakeKeyboardLayout(keyCodes: ["n": 99])
            #expect(try binding(text, layout: layout).keyCode == UInt32(code))
        }

        @Test(arguments: ["opt+n", "opt+shift+n", "alt+space", "opt+f5"])
        func optionOnlyShortcutsAreRefused(text: String) throws {
            let shortcut = try #require(Shortcut(parsing: text))
            #expect(throws: HotKeyBindingError.optionOnly) {
                try HotKeyBinding(shortcut: shortcut, layout: FakeKeyboardLayout.empty)
            }
        }

        @Test(arguments: ["ctrl+opt+n", "cmd+opt+n", "ctrl+opt+shift+n"])
        func optionWithControlOrCommandIsAccepted(text: String) throws {
            _ = try binding(text)
        }
    }
#endif
