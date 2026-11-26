#if os(macOS)
    import Carbon.HIToolbox
    import EMinorCore

    /// A shortcut translated to what Carbon's `RegisterEventHotKey` takes.
    public struct HotKeyBinding: Equatable, Sendable {
        public let modifiers: UInt32
        public let keyCode: UInt32

        /// Letters and digits are found in `layout`, so the shortcut follows the character on the keycap; when the
        /// layout has no such key they use the US position. Other keys have fixed codes.
        @MainActor
        public init(shortcut: Shortcut, layout: some KeyboardLayout) throws(HotKeyBindingError) {
            let isOptionOnly =
                shortcut.modifiers.contains(.option) && shortcut.modifiers.isDisjoint(with: [.control, .command])
            guard !isOptionOnly else {
                throw .optionOnly
            }
            modifiers = shortcut.modifiers.reduce(0) { $0 | $1.carbonMask }
            switch shortcut.key {
            case .letter(let character), .digit(let character):
                keyCode = layout.keyCode(typing: character) ?? Self.usPosition(of: character) ?? 0
            case .function(let number):
                keyCode = Self.functionKeyCodes[number] ?? 0
            case .space:
                keyCode = UInt32(kVK_Space)
            case .return:
                keyCode = UInt32(kVK_Return)
            case .tab:
                keyCode = UInt32(kVK_Tab)
            case .escape:
                keyCode = UInt32(kVK_Escape)
            case .up:
                keyCode = UInt32(kVK_UpArrow)
            case .down:
                keyCode = UInt32(kVK_DownArrow)
            case .left:
                keyCode = UInt32(kVK_LeftArrow)
            case .right:
                keyCode = UInt32(kVK_RightArrow)
            }
        }

        private static func usPosition(of character: Character) -> UInt32? {
            usPositions[character].map(UInt32.init)
        }

        private static let usPositions: [Character: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
            "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
            "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
            "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        ]

        private static let functionKeyCodes: [Int: UInt32] = [
            1: UInt32(kVK_F1), 2: UInt32(kVK_F2), 3: UInt32(kVK_F3), 4: UInt32(kVK_F4),
            5: UInt32(kVK_F5), 6: UInt32(kVK_F6), 7: UInt32(kVK_F7), 8: UInt32(kVK_F8),
            9: UInt32(kVK_F9), 10: UInt32(kVK_F10), 11: UInt32(kVK_F11), 12: UInt32(kVK_F12),
            13: UInt32(kVK_F13), 14: UInt32(kVK_F14), 15: UInt32(kVK_F15), 16: UInt32(kVK_F16),
            17: UInt32(kVK_F17), 18: UInt32(kVK_F18), 19: UInt32(kVK_F19), 20: UInt32(kVK_F20),
        ]
    }

    extension Shortcut.Modifier {
        fileprivate var carbonMask: UInt32 {
            switch self {
            case .control:
                UInt32(controlKey)
            case .option:
                UInt32(optionKey)
            case .shift:
                UInt32(shiftKey)
            case .command:
                UInt32(cmdKey)
            }
        }
    }
#endif
