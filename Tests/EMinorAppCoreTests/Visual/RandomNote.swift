#if os(macOS)
    import EMinorTestSupport
    import Foundation

    // Seeded notes and edits for the property tests of the visual model. The unicode style adds CRLF line breaks,
    // surrogate pairs and combining marks, and its edits land anywhere, so some split a pair or a CRLF
    enum RandomNote {
        enum Style: CaseIterable {
            case ascii
            case unicode
        }

        static let fragments = [
            "plain words here\n", "\n", "# Heading one\n", "## Sub heading\n", "**bold** and *italic* and ~~gone~~\n",
            "`code span` text\n", "[link](https://example.com/a) text\n", "![alt](img.png)\n",
            "- item one\n- item two\n  - nested\n", "1. first\n2. second\n", "- [ ] task\n- [x] done\n",
            "> quote line\n> more\n", "---\n", "```swift\nlet x = 1\n```\n",
            "| a | b |\n|---|---|\n| 1 | 2 |\n", "| h |\n|---|\n| c |\n\n", "Setext\n======\n",
            "text with \\* escape &amp; entity\n", "<div>html</div>\n", "[ref]: https://example.com\n",
            "***both*** text\n", "<https://example.com>\n",
        ]

        static let unicodeFragments = [
            "line one\r\nline two\r\n", "\r\n", "emoji \u{1F600} and **\u{1F600}bold** text\n",
            "cafe\u{301} *e\u{301}lan* text\n", "| \u{1F600} | b |\r\n|---|---|\r\n| 1 | e\u{301} |\r\n",
            "- \u{1F600} item\r\n- [x] done\r\n", "> quote \u{1F600}\r\n> more\r\n", "```\r\ncode \u{1F600}\r\n```\r\n",
            "# \u{1F600} heading\r\n", "[\u{1F600}](https://example.com/e\u{301}) text\n",
        ]

        // An unclosed fence swallows everything after it, so it only ever ends a note
        private static let unclosedFence = "```\nunclosed\n"

        private static let typed = ["*", "`", "|", "\n", " ", "-", "#", "~", "[", "]", "a", "bc"]
        private static let unicodeTyped = ["\r\n", "\r", "\u{1F600}", "e\u{301}", "\u{301}", "\n"]

        static func body(seed: UInt64, style: Style = .ascii) -> String {
            var generator = SeededGenerator(seed: seed)
            let count = Int.random(in: 1...14, using: &generator)
            let pool = style == .ascii ? fragments : fragments + unicodeFragments
            var body = (0..<count).map { _ in pool.randomElement(using: &generator) ?? "" }.joined()
            if Int.random(in: 0..<4, using: &generator) == 0 {
                body += unclosedFence
            }
            return body
        }

        enum Edit {
            case insert(String, at: Int)
            case delete(NSRange)
        }

        static func edit(in length: Int, style: Style = .ascii, generator: inout SeededGenerator) -> Edit {
            if length > 0, Bool.random(using: &generator) {
                let start = Int.random(in: 0..<length, using: &generator)
                let count = Int.random(in: 1...min(6, length - start), using: &generator)
                return .delete(NSRange(location: start, length: count))
            }
            let pool = style == .ascii ? typed : typed + unicodeTyped
            let text =
                Int.random(in: 0..<3, using: &generator) == 0
                ? (fragments.randomElement(using: &generator) ?? "")
                : (pool.randomElement(using: &generator) ?? "")
            return .insert(text, at: Int.random(in: 0...length, using: &generator))
        }

        static func isLetter(_ unit: UInt16) -> Bool {
            (65...90).contains(unit) || (97...122).contains(unit)
        }
    }
#endif
