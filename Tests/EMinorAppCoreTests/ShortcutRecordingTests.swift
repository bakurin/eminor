#if os(macOS)
    import Carbon.HIToolbox
    import EMinorAppCore
    import EMinorCore
    import Testing

    @MainActor
    struct ShortcutRecordingTests {
        private func layout(named name: String) -> FakeKeyboardLayout {
            switch name {
            case "qwertz": .qwertz
            case "azerty": .azerty
            default: .empty
            }
        }

        private func record(
            _ code: Int,
            _ modifiers: Set<Shortcut.Modifier> = [.control],
            layout: FakeKeyboardLayout = .empty
        ) -> RecordedKey {
            ShortcutRecording.shortcut(keyCode: UInt16(code), modifiers: modifiers, layout: layout)
        }

        private func shortcut(_ text: String) throws -> RecordedKey {
            .shortcut(try #require(Shortcut(parsing: text)))
        }

        @Test
        func qwertyRecordsTheLettersAtTheirAnsiPositions() throws {
            #expect(try record(kVK_ANSI_Z) == shortcut("ctrl+z"))
            #expect(try record(kVK_ANSI_Y) == shortcut("ctrl+y"))
            #expect(try record(kVK_ANSI_5) == shortcut("ctrl+5"))
        }

        @Test
        func qwertzSwapsTheZAndYKeys() throws {
            #expect(try record(kVK_ANSI_Z, layout: .qwertz) == shortcut("ctrl+y"))
            #expect(try record(kVK_ANSI_Y, layout: .qwertz) == shortcut("ctrl+z"))
        }

        @Test
        func azertyMKeyTypesACommaAndIsUnsupported() {
            #expect(record(kVK_ANSI_M, layout: .azerty) == .unsupportedKey)
        }

        @Test
        func azertySemicolonKeyRecordsM() throws {
            #expect(try record(kVK_ANSI_Semicolon, layout: .azerty) == shortcut("ctrl+m"))
        }

        @Test
        func azertyDigitRowTypesSymbolsAndIsUnsupported() {
            #expect(record(kVK_ANSI_1, layout: .azerty) == .unsupportedKey)
        }

        @Test
        func layoutWithoutTheKeyFallsBackToAnsiWhenTheBindingAgrees() throws {
            let layout = FakeKeyboardLayout(keyCodes: ["x": UInt32(kVK_ANSI_Q)])
            #expect(try record(kVK_ANSI_N, layout: layout) == shortcut("ctrl+n"))
        }

        @Test
        func fallbackIsRefusedWhenTheLayoutPlacesTheLetterElsewhere() {
            // `n` is typed by another key, so registering `n` would not trigger the pressed one
            let layout = FakeKeyboardLayout(keyCodes: ["n": UInt32(kVK_ANSI_B), "b": UInt32(kVK_ANSI_X)])
            #expect(record(kVK_ANSI_N, layout: layout) == .unsupportedKey)
        }

        @Test(
            arguments: [
                (kVK_F1, "ctrl+f1"), (kVK_F12, "ctrl+f12"), (kVK_F13, "ctrl+f13"), (kVK_F20, "ctrl+f20"),
                (kVK_Space, "ctrl+space"), (kVK_Return, "ctrl+return"), (kVK_Tab, "ctrl+tab"),
                (kVK_UpArrow, "ctrl+up"), (kVK_DownArrow, "ctrl+down"),
                (kVK_LeftArrow, "ctrl+left"), (kVK_RightArrow, "ctrl+right"),
            ]
        )
        func fixedKeysIgnoreTheLayout(code: Int, text: String) throws {
            #expect(try record(code, layout: .azerty) == shortcut(text))
        }

        @Test
        func escapeAloneCancels() {
            #expect(record(kVK_Escape, []) == .cancel)
        }

        @Test
        func escapeWithShiftOnlyIsNotACancelAndNeedsAModifier() {
            #expect(record(kVK_Escape, [.shift]) == .needsModifier)
        }

        @Test
        func controlEscapeIsAShortcut() throws {
            #expect(try record(kVK_Escape) == shortcut("ctrl+escape"))
        }

        @Test(arguments: [Set<Shortcut.Modifier>([]), [.shift]])
        func letterWithoutControlOptionOrCommandNeedsAModifier(modifiers: Set<Shortcut.Modifier>) {
            #expect(record(kVK_ANSI_A, modifiers) == .needsModifier)
        }

        @Test
        func unsupportedKeyIsReported() {
            #expect(record(kVK_ANSI_Minus) == .unsupportedKey)
        }

        @Test
        func optionOnlyIsAValidShortcut() throws {
            #expect(try record(kVK_ANSI_N, [.option]) == shortcut("opt+n"))
        }

        @Test(arguments: ["qwerty", "qwertz", "azerty"])
        func bindingsRoundTripBothWays(name: String) throws {
            let layout = layout(named: name)
            let shortcuts =
                (Array("abcdefghijklmnopqrstuvwxyz").map { "ctrl+\($0)" })
                + (0...9).map { "ctrl+\($0)" } + ["ctrl+f1", "ctrl+f20", "ctrl+space", "ctrl+escape", "ctrl+left"]
            for text in shortcuts {
                let expected = try #require(Shortcut(parsing: text))
                let binding = try HotKeyBinding(shortcut: expected, layout: layout)
                let recorded = ShortcutRecording.shortcut(
                    keyCode: UInt16(binding.keyCode),
                    modifiers: expected.modifiers,
                    layout: layout
                )
                switch recorded {
                case .shortcut(let value):
                    #expect(value == expected)
                    #expect(try HotKeyBinding(shortcut: value, layout: layout).keyCode == binding.keyCode)
                case .unsupportedKey:
                    // A shortcut the layout cannot type is not reachable by pressing a key
                    #expect(layout.keyCode(typing: try #require(text.last)) == nil)
                default:
                    Issue.record("unexpected result \(recorded) for \(text)")
                }
            }
        }
    }
#endif
