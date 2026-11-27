/// A global keyboard shortcut in the text form the settings file uses, such as `ctrl+opt+n`.
///
/// A shortcut has at least one of `control`, `option` or `command`, so it can never swallow plain typing, and
/// exactly one key. Its `description` is the canonical form: lowercase, modifiers in `Modifier.allCases` order,
/// then the key.
public struct Shortcut: Hashable, Sendable {
    /// A modifier key. `allCases` is the canonical order: `ctrl+opt+shift+cmd`.
    public enum Modifier: CaseIterable, Sendable {
        case control
        case option
        case shift
        case command
    }

    /// The non-modifier key of a shortcut.
    public enum Key: Hashable, Sendable {
        /// A lowercase ASCII letter, `a` to `z`.
        case letter(Character)
        /// An ASCII digit, `0` to `9`.
        case digit(Character)
        /// A function key, `1` to `20`.
        case function(Int)
        case space
        case `return`
        case tab
        case escape
        case up
        case down
        case left
        case right
    }

    public let modifiers: Set<Modifier>
    public let key: Key

    /// Builds a shortcut from its parts, or returns `nil` when the key is out of range (see ``Key``) or the modifiers
    /// include none of control, option and command.
    public init?(modifiers: Set<Modifier>, key: Key) {
        guard !modifiers.isDisjoint(with: [.control, .option, .command]) else {
            return nil
        }
        switch key {
        case .letter(let character):
            guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
                ("a"..."z").contains(scalar)
            else {
                return nil
            }
        case .digit(let character):
            guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
                CharacterClass.isASCIIDigit(scalar)
            else {
                return nil
            }
        case .function(let number):
            guard Key.functionKeyRange.contains(number) else {
                return nil
            }
        default:
            break
        }
        self.modifiers = modifiers
        self.key = key
    }

    /// Parses a shortcut such as `ctrl+opt+n` or `CMD+Shift+Space`.
    ///
    /// Parts are joined by `+` with no surrounding whitespace, and the key comes last. Letters are matched
    /// case-insensitively for ASCII only; the aliases `control`, `option`, `alt` and `command` are accepted.
    /// Returns `nil` for any input that is not a valid shortcut, including a repeated modifier.
    public init?(parsing text: String) {
        // Unicode lowercasing would accept lookalikes such as the Kelvin sign, which lowercases to `k`
        guard text.unicodeScalars.allSatisfy(\.isASCII) else {
            return nil
        }
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
        guard let keyPart = parts.last, let key = Key(name: keyPart) else {
            return nil
        }
        var modifiers: Set<Modifier> = []
        for part in parts.dropLast() {
            guard let modifier = Modifier(name: part), modifiers.insert(modifier).inserted else {
                return nil
            }
        }
        self.init(modifiers: modifiers, key: key)
    }
}

extension Shortcut: CustomStringConvertible {
    /// The canonical form, such as `ctrl+opt+n`.
    public var description: String {
        let names = Modifier.allCases.filter(modifiers.contains).map(\.name) + [key.name]
        return names.joined(separator: "+")
    }
}

extension Shortcut.Modifier {
    fileprivate init?(name: Substring) {
        switch name {
        case "ctrl", "control":
            self = .control
        case "opt", "option", "alt":
            self = .option
        case "shift":
            self = .shift
        case "cmd", "command":
            self = .command
        default:
            return nil
        }
    }

    fileprivate var name: String {
        switch self {
        case .control:
            "ctrl"
        case .option:
            "opt"
        case .shift:
            "shift"
        case .command:
            "cmd"
        }
    }
}

extension Shortcut.Key {
    fileprivate init?(name: Substring) {
        switch name {
        case "space":
            self = .space
        case "return":
            self = .return
        case "tab":
            self = .tab
        case "escape":
            self = .escape
        case "up":
            self = .up
        case "down":
            self = .down
        case "left":
            self = .left
        case "right":
            self = .right
        default:
            guard let key = Self(singleCharacter: name) ?? Self(functionKeyName: name) else {
                return nil
            }
            self = key
        }
    }

    fileprivate static let functionKeyRange = 1...20

    private init?(singleCharacter name: Substring) {
        guard name.unicodeScalars.count == 1, let scalar = name.unicodeScalars.first else {
            return nil
        }
        if ("a"..."z").contains(scalar) {
            self = .letter(Character(scalar))
        } else if CharacterClass.isASCIIDigit(scalar) {
            self = .digit(Character(scalar))
        } else {
            return nil
        }
    }

    private init?(functionKeyName name: Substring) {
        let digits = name.dropFirst()
        // A leading zero would give one key two spellings (`f1`, `f01`)
        guard name.first == "f", digits.first != "0",
            !digits.isEmpty, digits.unicodeScalars.allSatisfy(CharacterClass.isASCIIDigit),
            let number = Int(digits), Self.functionKeyRange.contains(number)
        else {
            return nil
        }
        self = .function(number)
    }

    fileprivate var name: String {
        switch self {
        case .letter(let character), .digit(let character):
            String(character)
        case .function(let number):
            "f\(number)"
        case .space:
            "space"
        case .return:
            "return"
        case .tab:
            "tab"
        case .escape:
            "escape"
        case .up:
            "up"
        case .down:
            "down"
        case .left:
            "left"
        case .right:
            "right"
        }
    }
}
