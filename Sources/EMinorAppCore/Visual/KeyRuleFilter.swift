#if os(macOS)
    import EMinorCore
    import Foundation

    /// Cheap checks on the editor's bridged string that decide whether the core's line-structure reading is worth its
    /// time. They only rule work out, so a `true` answer never means that a rule applies.
    public enum KeyRuleFilter {
        /// Whether a line the selection touches can carry a key rule: a list or quote marker, indentation or a table.
        public static func mayHaveKeyRule(in selection: NSRange, text: NSString) -> Bool {
            var position = selection.location
            let end = NSMaxRange(selection)
            while true {
                let line = UTF16Text.lineRange(containing: position, in: text)
                if mayCarryKeyRule(line: line, in: text) {
                    return true
                }
                position = NSMaxRange(line)
                if position > end || position >= text.length {
                    return false
                }
            }
        }

        /// Whether the line after the one holding `offset` starts a code fence, after any quote markers and blanks.
        public static func nextLineIsFence(after offset: Int, text: NSString) -> Bool {
            var position = NSMaxRange(UTF16Text.lineRange(containing: offset, in: text))
            while position < text.length, leadingCharacters.contains(text.character(at: position)) {
                position += 1
            }
            guard position + 3 <= text.length else {
                return false
            }
            let first = text.character(at: position)
            return (first == backtick || first == tilde) && text.character(at: position + 1) == first
                && text.character(at: position + 2) == first
        }

        private static func mayCarryKeyRule(line: NSRange, in text: NSString) -> Bool {
            guard line.length > 0, let first = Unicode.Scalar(text.character(at: line.location)) else {
                return false
            }
            if markerStarts.unicodeScalars.contains(first) {
                return true
            }
            return text.range(of: "|", range: line).location != NSNotFound
        }

        private static let markerStarts = " \t-*+0123456789>"
        private static let leadingCharacters: [unichar] = [space, tab, quoteMarker]
        private static let space = unichar(UInt8(ascii: " "))
        private static let tab = unichar(UInt8(ascii: "\t"))
        private static let quoteMarker = unichar(UInt8(ascii: ">"))
        private static let backtick: unichar = unichar(UInt8(ascii: "`"))
        private static let tilde: unichar = unichar(UInt8(ascii: "~"))
    }
#endif
