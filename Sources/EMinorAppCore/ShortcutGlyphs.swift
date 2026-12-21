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

    extension Shortcut {
        /// The shortcut as the menus show it, or `nil` for a key `Shortcut` cannot express, such as `,`.
        public init?(_ panelShortcut: PanelShortcut) {
            let modifiers: Set<Modifier>
            let character: Character
            switch panelShortcut {
            case .command(let key):
                (modifiers, character) = ([.command], key)
            case .commandShift(let key):
                (modifiers, character) = ([.command, .shift], key)
            case .commandOption(let key):
                (modifiers, character) = ([.command, .option], key)
            case .control(let key):
                (modifiers, character) = ([.control], key)
            }
            let key: Key
            if character == "\r" {
                key = .return
            } else if character.isASCII, character.isLetter {
                key = .letter(Character(character.lowercased()))
            } else if character.isASCII, character.isNumber {
                key = .digit(character)
            } else {
                return nil
            }
            self.init(modifiers: modifiers, key: key)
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
