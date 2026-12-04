/// Classifies characters for tags, filename slugs and setting values.
enum CharacterClass {
    /// Whether `character` counts as a letter or a number.
    ///
    /// Classification is per grapheme cluster, so combining marks stay with their base letter. Emoji are never
    /// letters or numbers, including clusters whose first scalar is a digit or a letter (`1️⃣`, `a` + ZWJ).
    static func isLetterOrNumber(_ character: Character) -> Bool {
        guard character.isLetter || character.isNumber else {
            return false
        }
        return !character.unicodeScalars.contains(where: isEmojiMarker)
    }

    /// Whether `scalar` is an ASCII digit, `0` to `9`. Digits of other scripts do not count.
    static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0"..."9").contains(scalar)
    }

    /// Whether `byte` is an ASCII digit, `0` to `9`.
    static func isASCIIDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    /// Whether `byte` is an ASCII letter, `a` to `z` or `A` to `Z`.
    static func isASCIILetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
    }

    /// `byte` with ASCII uppercase letters folded to lowercase; every other byte is returned unchanged.
    static func asciiLowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 0x20 : byte
    }

    /// Whether `byte` is ASCII whitespace: space, tab, line feed, vertical tab, form feed or carriage return.
    static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || (UInt8(ascii: "\t")...UInt8(ascii: "\r")).contains(byte)
    }

    private static func isEmojiMarker(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xFE0F, 0x20E3, 0x200D:
            true
        default:
            scalar.properties.isEmojiPresentation
        }
    }
}
