import Foundation

/// Folds text for search so that case and accents do not affect matching.
enum SearchText {
    /// The search form of `text`: lowercase, without combining diacritical marks, NFC.
    ///
    /// Only marks that canonical decomposition separates from their base letter are removed, so letters without a
    /// decomposition stay distinct (`ø`, `đ`, `ß`), compatibility characters are kept (`ﬁ`), and marks outside the
    /// combining diacritical blocks (Indic vowel signs, the kana voicing mark) survive.
    static func folded(_ text: some StringProtocol) -> String {
        // Lowercasing first lets its own output (such as the dot of a lowercased `İ`) be decomposed and dropped too,
        // and composing last keeps the result NFC whatever lowercasing produced
        let decomposed = String(text).lowercased().decomposedStringWithCanonicalMapping
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: decomposed.unicodeScalars.filter { !isDroppedMark($0) })
        return String(scalars).precomposedStringWithCanonicalMapping
    }

    /// Whether folded `text` contains folded `word`.
    ///
    /// Both arguments must already be folded: the comparison is on UTF-8 bytes, which agree only when both sides are
    /// in the same normal form.
    static func contains(word: String, in text: String) -> Bool {
        text.utf8.firstRange(of: word.utf8) != nil
    }

    private static func isDroppedMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0300...0x036F, 0x1AB0...0x1AFF, 0x1DC0...0x1DFF, 0x20D0...0x20FF, 0xFE20...0xFE2F:
            true
        default:
            false
        }
    }
}
