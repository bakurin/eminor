#if os(macOS)
    import EMinorCore

    /// Menu-style text for a shortcut, such as `⌃⌥N`.
    public enum ShortcutGlyphs {
        public static func string(for shortcut: Shortcut) -> String {
            let modifiers = Shortcut.Modifier.allCases
                .filter(shortcut.modifiers.contains)
                .map(\.glyph)
                .joined()
            return modifiers + shortcut.key.glyph
        }
    }

    extension Shortcut.Modifier {
        fileprivate var glyph: String {
            switch self {
            case .control:
                "⌃"
            case .option:
                "⌥"
            case .shift:
                "⇧"
            case .command:
                "⌘"
            }
        }
    }

    extension Shortcut.Key {
        fileprivate var glyph: String {
            switch self {
            case .letter(let character):
                character.uppercased()
            case .digit(let character):
                String(character)
            case .function(let number):
                "F\(number)"
            case .space:
                "␣"
            case .return:
                "↩"
            case .tab:
                "⇥"
            case .escape:
                "⎋"
            case .up:
                "↑"
            case .down:
                "↓"
            case .left:
                "←"
            case .right:
                "→"
            }
        }
    }
#endif
