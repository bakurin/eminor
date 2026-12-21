#if os(macOS)
    import Carbon.HIToolbox
    import EMinorCore

    // Virtual key codes shared by the shortcut-to-binding and key-to-shortcut mappings
    public enum KeyCodes {
        static func usPosition(of character: Character) -> UInt32? {
            usPositions[character]
        }

        // Not in `usPositions`: the hotkey must not accept the bracket keys
        static let leftBracket = UInt32(kVK_ANSI_LeftBracket)
        static let rightBracket = UInt32(kVK_ANSI_RightBracket)

        public static let returnKey = UInt32(kVK_Return)
        public static let keypadEnter = UInt32(kVK_ANSI_KeypadEnter)

        private static let usPositions: [Character: UInt32] = [
            "a": UInt32(kVK_ANSI_A), "b": UInt32(kVK_ANSI_B), "c": UInt32(kVK_ANSI_C), "d": UInt32(kVK_ANSI_D),
            "e": UInt32(kVK_ANSI_E), "f": UInt32(kVK_ANSI_F), "g": UInt32(kVK_ANSI_G), "h": UInt32(kVK_ANSI_H),
            "i": UInt32(kVK_ANSI_I), "j": UInt32(kVK_ANSI_J), "k": UInt32(kVK_ANSI_K), "l": UInt32(kVK_ANSI_L),
            "m": UInt32(kVK_ANSI_M), "n": UInt32(kVK_ANSI_N), "o": UInt32(kVK_ANSI_O), "p": UInt32(kVK_ANSI_P),
            "q": UInt32(kVK_ANSI_Q), "r": UInt32(kVK_ANSI_R), "s": UInt32(kVK_ANSI_S), "t": UInt32(kVK_ANSI_T),
            "u": UInt32(kVK_ANSI_U), "v": UInt32(kVK_ANSI_V), "w": UInt32(kVK_ANSI_W), "x": UInt32(kVK_ANSI_X),
            "y": UInt32(kVK_ANSI_Y), "z": UInt32(kVK_ANSI_Z),
            "0": UInt32(kVK_ANSI_0), "1": UInt32(kVK_ANSI_1), "2": UInt32(kVK_ANSI_2), "3": UInt32(kVK_ANSI_3),
            "4": UInt32(kVK_ANSI_4), "5": UInt32(kVK_ANSI_5), "6": UInt32(kVK_ANSI_6), "7": UInt32(kVK_ANSI_7),
            "8": UInt32(kVK_ANSI_8), "9": UInt32(kVK_ANSI_9),
        ]

        private static let functionKeys: [Int: UInt32] = [
            1: UInt32(kVK_F1), 2: UInt32(kVK_F2), 3: UInt32(kVK_F3), 4: UInt32(kVK_F4),
            5: UInt32(kVK_F5), 6: UInt32(kVK_F6), 7: UInt32(kVK_F7), 8: UInt32(kVK_F8),
            9: UInt32(kVK_F9), 10: UInt32(kVK_F10), 11: UInt32(kVK_F11), 12: UInt32(kVK_F12),
            13: UInt32(kVK_F13), 14: UInt32(kVK_F14), 15: UInt32(kVK_F15), 16: UInt32(kVK_F16),
            17: UInt32(kVK_F17), 18: UInt32(kVK_F18), 19: UInt32(kVK_F19), 20: UInt32(kVK_F20),
        ]

        static func functionKeyCode(_ number: Int) -> UInt32? {
            functionKeys[number]
        }

        static func fixedKey(forKeyCode code: UInt32) -> Shortcut.Key? {
            if let number = functionKeys.first(where: { $0.value == code })?.key {
                return .function(number)
            }
            switch Int(code) {
            case kVK_Space: return .space
            case kVK_Return: return .return
            case kVK_Tab: return .tab
            case kVK_Escape: return .escape
            case kVK_UpArrow: return .up
            case kVK_DownArrow: return .down
            case kVK_LeftArrow: return .left
            case kVK_RightArrow: return .right
            default: return nil
            }
        }

        static func ansiCharacter(forKeyCode code: UInt32) -> Character? {
            usPositions.first(where: { $0.value == code })?.key
        }
    }
#endif
