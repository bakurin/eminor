/// Classifies user-perceived characters for tags and filename slugs.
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

    private static func isEmojiMarker(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xFE0F, 0x20E3, 0x200D:
            true
        default:
            scalar.properties.isEmojiPresentation
        }
    }
}
