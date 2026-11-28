import Testing

@testable import EMinorCore

struct CodeHighlighterTests {
    struct Piece: Equatable, CustomStringConvertible {
        let kind: SpanKinds
        let text: String

        init(_ kind: SpanKinds, _ text: String) {
            self.kind = kind
            self.text = text
        }

        var description: String { "(\(kind.rawValue), \(text))" }
    }

    // Joins the lines with LF and computes each line's range while joining, so no test splits text into lines
    static func tokens(_ language: String, _ lines: [String]) throws -> [Piece] {
        var bytes: [UInt8] = []
        var ranges: [Range<Int>] = []
        for (index, line) in lines.enumerated() {
            if index > 0 {
                bytes.append(UInt8(ascii: "\n"))
            }
            let start = bytes.count
            bytes.append(contentsOf: Array(line.utf8))
            ranges.append(start..<bytes.count)
        }
        let resolved = try #require(CodeLanguage.named(ArraySlice(Array(language.utf8))))
        return CodeHighlighter(language: resolved).tokens(in: bytes, lines: ranges).map { token in
            Piece(token.kind, String(decoding: bytes[token.range], as: UTF8.self))
        }
    }

    static func tokens(_ language: String, _ line: String) throws -> [Piece] {
        try tokens(language, [line])
    }

    struct KeywordCase: CustomTestStringConvertible {
        let language: String
        let keyword: String
        let notKeywords: [String]

        var testDescription: String { language }
    }

    @Test(arguments: [
        KeywordCase(language: "swift", keyword: "func", notKeywords: ["funcs", "función", "Func", "FUNC", "_func"]),
        KeywordCase(language: "go", keyword: "func", notKeywords: ["funcs", "función", "Func"]),
        KeywordCase(language: "js", keyword: "function", notKeywords: ["functions", "función", "Function"]),
        KeywordCase(language: "ts", keyword: "interface", notKeywords: ["interfaces", "Interface"]),
        KeywordCase(language: "php", keyword: "function", notKeywords: ["$function", "functions", "Function2"]),
        KeywordCase(language: "py", keyword: "def", notKeywords: ["defs", "none", "NONE", "Def"]),
        KeywordCase(language: "sh", keyword: "fi", notKeywords: ["fib", "FI", "$fi"]),
        KeywordCase(language: "yaml", keyword: "null", notKeywords: ["nulls", "Null", "NULL"]),
        KeywordCase(language: "json", keyword: "true", notKeywords: ["True", "trues", "truée"]),
        KeywordCase(language: "sql", keyword: "select", notKeywords: ["selected", "selecté", "_select"]),
    ])
    func keywordsMatchWholeWordsOnly(_ testCase: KeywordCase) throws {
        let keyword = SpanKinds([.codeKeyword])
        #expect(try Self.tokens(testCase.language, testCase.keyword) == [Piece(keyword, testCase.keyword)])
        #expect(
            try Self.tokens(testCase.language, "x \(testCase.keyword) y")
                == [Piece(keyword, testCase.keyword)]
        )
        for word in testCase.notKeywords {
            #expect(try Self.tokens(testCase.language, word).isEmpty, "\(word)")
        }
    }

    @Test(arguments: ["SELECT", "select", "Select", "sElEcT"])
    func sqlKeywordsIgnoreCase(word: String) throws {
        #expect(try Self.tokens("sql", word) == [Piece(.codeKeyword, word)])
    }

    @Test
    func sqlKeywordLongerThanTheLongestIsPlain() throws {
        #expect(try Self.tokens("sql", "selectselectselectselectselectselect").isEmpty)
    }

    @Test
    func keywordsAreFoundBetweenPunctuation() throws {
        #expect(
            try Self.tokens("swift", "if(x){return}")
                == [Piece(.codeKeyword, "if"), Piece(.codeKeyword, "return")]
        )
    }

    @Test(arguments: [
        ("42", ["42"]),
        ("3.14", ["3.14"]),
        ("0x1F", ["0x1F"]),
        ("1_000", ["1_000"]),
        ("x1", []),
        (".5", ["5"]),
        ("a.5", ["5"]),
        ("1.", ["1"]),
        ("1.2.3", ["1.2.3"]),
        ("1..5", ["1", "5"]),
        ("0.5.toFixed", ["0.5"]),
        ("1e-5", ["1e", "5"]),
        ("$1", []),
        ("f(1, 2)", ["1", "2"]),
        ("1é", ["1é"]),
    ])
    func numbers(text: String, numbers: [String]) throws {
        #expect(try Self.tokens("js", text) == numbers.map { Piece(.codeNumber, $0) })
    }

    @Test
    func keywordsAndNumbersShareALine() throws {
        #expect(
            try Self.tokens("py", "return 42")
                == [Piece(.codeKeyword, "return"), Piece(.codeNumber, "42")]
        )
    }

    @Test
    func tokensStayInsideTheirLineRanges() throws {
        let pieces = try Self.tokens("go", ["func 1", "", "var 2"])
        #expect(
            pieces == [
                Piece(.codeKeyword, "func"), Piece(.codeNumber, "1"),
                Piece(.codeKeyword, "var"), Piece(.codeNumber, "2"),
            ]
        )
    }

    @Test
    func aWordDoesNotContinueAcrossALineRange() throws {
        #expect(try Self.tokens("go", ["fu", "nc"]).isEmpty)
    }

    @Test
    func nonASCIITextBeforeAKeywordKeepsOffsetsRight() throws {
        #expect(try Self.tokens("swift", "é日 func") == [Piece(.codeKeyword, "func")])
    }

    private static func string(_ text: String) -> Piece { Piece(.codeString, text) }
    private static func comment(_ text: String) -> Piece { Piece(.codeComment, text) }

    struct StringCase: CustomTestStringConvertible {
        let language: String
        let source: String
        let strings: [String]

        var testDescription: String { "\(language) \(source)" }
    }

    @Test(arguments: [
        StringCase(language: "swift", source: "x \"a\\\"b\" y", strings: ["\"a\\\"b\""]),
        StringCase(language: "go", source: "x \"a\\\"b\" 'c\\'' y", strings: ["\"a\\\"b\"", "'c\\''"]),
        StringCase(language: "go", source: "`a\\` b", strings: ["`a\\`"]),
        StringCase(
            language: "js",
            source: "`a\\`b` 'c\\'d' \"e\\\"f\"",
            strings: ["`a\\`b`", "'c\\'d'", "\"e\\\"f\""]
        ),
        StringCase(language: "ts", source: "\"a\\\"b\"", strings: ["\"a\\\"b\""]),
        StringCase(language: "php", source: "\"a\\\"b\" 'c\\'d'", strings: ["\"a\\\"b\"", "'c\\'d'"]),
        StringCase(language: "py", source: "f\"x\" rb'y' \"a\\\"b\"", strings: ["\"x\"", "'y'", "\"a\\\"b\""]),
        StringCase(language: "sh", source: "\"a\\\"b\" 'a\\' b", strings: ["\"a\\\"b\"", "'a\\'"]),
        StringCase(language: "yaml", source: "key: 'v' \"a\\\"b\"", strings: ["'v'", "\"a\\\"b\""]),
        StringCase(language: "yaml", source: "k: 'it''s' 'a\\' b", strings: ["'it''s'", "'a\\'"]),
        StringCase(language: "yaml", source: "It's fine", strings: []),
        StringCase(language: "json", source: "{\"a\\\"b\": 1}", strings: ["\"a\\\"b\""]),
        StringCase(language: "sql", source: "'it''s' 'a\\' b", strings: ["'it''s'", "'a\\'"]),
        StringCase(language: "sql", source: "''''", strings: ["''''"]),
        StringCase(language: "js", source: "\"\"\"", strings: ["\"\"", "\""]),
        StringCase(language: "swift", source: "\"\"\"a\" b\"\"\"", strings: ["\"\"\"a\" b\"\"\""]),
        StringCase(language: "py", source: "\"\"\"a\" b\"\"\"", strings: ["\"\"\"a\" b\"\"\""]),
    ])
    func strings(_ testCase: StringCase) throws {
        let pieces = try Self.tokens(testCase.language, testCase.source).filter { $0.kind == .codeString }
        #expect(pieces == testCase.strings.map(Self.string))
    }

    @Test
    func stringPrefixStaysPlain() throws {
        #expect(try Self.tokens("py", "f\"x\"") == [Self.string("\"x\"")])
        #expect(try Self.tokens("py", "rb'x'") == [Self.string("'x'")])
    }

    @Test
    func keywordsInsideStringsAreNotTokenizedSeparately() throws {
        #expect(try Self.tokens("py", "\"if 1 def\"") == [Self.string("\"if 1 def\"")])
    }

    struct CommentCase: CustomTestStringConvertible {
        let language: String
        let source: String
        let expected: [Piece]

        init(_ language: String, _ source: String, _ expected: [Piece]) {
            self.language = language
            self.source = source
            self.expected = expected
        }

        var testDescription: String { "\(language) \(source)" }
    }

    @Test(arguments: [
        CommentCase("swift", "x // note if 1", [comment("// note if 1")]),
        CommentCase("go", "x // note", [comment("// note")]),
        CommentCase("js", "a /* b */ c", [comment("/* b */")]),
        CommentCase("php", "a # note", [comment("# note")]),
        CommentCase("php", "a // note", [comment("// note")]),
        CommentCase("py", "# note 'x' if", [comment("# note 'x' if")]),
        CommentCase("sh", "x # note", [comment("# note")]),
        CommentCase("yaml", "k: v # note", [comment("# note")]),
        CommentCase("sql", "select -- note 1", [Piece(.codeKeyword, "select"), comment("-- note 1")]),
        CommentCase("sql", "a /* b */ c", [comment("/* b */")]),
    ])
    func comments(_ testCase: CommentCase) throws {
        #expect(try Self.tokens(testCase.language, testCase.source) == testCase.expected)
    }

    @Test(arguments: [("sh", "$#"), ("sh", "a#b"), ("sh", "echo $#"), ("yaml", "a#b")])
    func hashInsideAWordIsNotAComment(language: String, source: String) throws {
        #expect(try Self.tokens(language, source).filter { $0.kind == .codeComment }.isEmpty)
    }

    @Test(arguments: [("py", "x = 1#c", "#c"), ("py", "\"s\"#c", "#c"), ("php", "$x = 1;#c", "#c")])
    func hashAfterCodeStartsACommentOutsideShellAndYAML(language: String, source: String, comment: String) throws {
        #expect(try Self.tokens(language, source).filter { $0.kind == .codeComment } == [Self.comment(comment)])
    }

    @Test
    func apostropheInAShellWordIsNotAString() throws {
        #expect(try Self.tokens("sh", "echo don't if").filter { $0.kind == .codeString }.isEmpty)
        #expect(try Self.tokens("sh", "echo 'a b'") == [Self.string("'a b'")])
    }

    @Test(arguments: [
        ("js", "\"http://x\"", "\"http://x\""),
        ("go", "\"http://x\"", "\"http://x\""),
        ("swift", "\"a /* b\"", "\"a /* b\""),
        ("sql", "'a -- b'", "'a -- b'"),
        ("sh", "\"a # b\"", "\"a # b\""),
        ("py", "\"a # b\"", "\"a # b\""),
    ])
    func commentMarkersInsideStringsStayStrings(language: String, source: String, string: String) throws {
        #expect(try Self.tokens(language, source) == [Self.string(string)])
    }

    @Test
    func quotesAndBlockMarkersInsideLineCommentsStayComment() throws {
        #expect(try Self.tokens("sh", "# note 'x if") == [Self.comment("# note 'x if")])
        #expect(try Self.tokens("js", ["// a /* b", "if"]) == [Self.comment("// a /* b"), Piece(.codeKeyword, "if")])
    }

    @Test
    func hashAtLineStartAndAfterWhitespaceIsAComment() throws {
        #expect(try Self.tokens("sh", "#a") == [Self.comment("#a")])
        #expect(try Self.tokens("sh", "x\t#a") == [Self.comment("#a")])
    }

    @Test
    func jsonHasNoComments() throws {
        #expect(try Self.tokens("json", "// x").isEmpty)
    }

    @Test
    func blockCommentSpansLinesWithOneTokenPerNonEmptyLine() throws {
        #expect(
            try Self.tokens("js", ["a /* x", "", "y", "z */ 1"])
                == [Self.comment("/* x"), Self.comment("y"), Self.comment("z */"), Piece(.codeNumber, "1")]
        )
    }

    @Test
    func unterminatedBlockCommentRunsToTheBlockEnd() throws {
        #expect(try Self.tokens("js", ["/* x", "if 1"]) == [Self.comment("/* x"), Self.comment("if 1")])
    }

    @Test
    func multiLineStringsContinueOverLines() throws {
        #expect(
            try Self.tokens("py", ["x = \"\"\"a", "", "b\"\"\" 1"])
                == [Self.string("\"\"\"a"), Self.string("b\"\"\""), Piece(.codeNumber, "1")]
        )
        #expect(
            try Self.tokens("py", ["'''a", "if", "'''"]) == [
                Self.string("'''a"), Self.string("if"), Self.string("'''"),
            ]
        )
        #expect(try Self.tokens("js", ["`a", "b`"]) == [Self.string("`a"), Self.string("b`")])
    }

    @Test
    func unterminatedMultiLineStringRunsToTheBlockEnd() throws {
        #expect(try Self.tokens("go", ["`a", "if"]) == [Self.string("`a"), Self.string("if")])
    }

    @Test
    func unterminatedSingleLineStringEndsAtItsLine() throws {
        #expect(
            try Self.tokens("js", ["x = \"abc", "return 1"])
                == [Self.string("\"abc"), Piece(.codeKeyword, "return"), Piece(.codeNumber, "1")]
        )
    }

    @Test
    func backslashAtLineEnd() throws {
        #expect(try Self.tokens("js", ["\"a\\", "return"]) == [Self.string("\"a\\"), Piece(.codeKeyword, "return")])
        #expect(
            try Self.tokens("py", ["\"\"\"a\\", "b\"\"\""]) == [Self.string("\"\"\"a\\"), Self.string("b\"\"\"")]
        )
        #expect(try Self.tokens("js", ["`a\\", "b`"]) == [Self.string("`a\\"), Self.string("b`")])
    }

    struct LanguageRow: CustomTestStringConvertible {
        let language: String
        let lineComment: [String]
        let blockComment: Bool
        let string: String
        let keyword: String

        var testDescription: String { language }
    }

    @Test(arguments: [
        LanguageRow(language: "swift", lineComment: ["//"], blockComment: true, string: "\"s\"", keyword: "let"),
        LanguageRow(language: "go", lineComment: ["//"], blockComment: true, string: "\"s\"", keyword: "func"),
        LanguageRow(language: "js", lineComment: ["//"], blockComment: true, string: "'s'", keyword: "const"),
        LanguageRow(language: "ts", lineComment: ["//"], blockComment: true, string: "`s`", keyword: "type"),
        LanguageRow(language: "php", lineComment: ["//", "#"], blockComment: true, string: "'s'", keyword: "echo"),
        LanguageRow(language: "py", lineComment: ["#"], blockComment: false, string: "'''s'''", keyword: "def"),
        LanguageRow(language: "sh", lineComment: ["#"], blockComment: false, string: "'s'", keyword: "then"),
        LanguageRow(language: "yaml", lineComment: ["#"], blockComment: false, string: "\"s\"", keyword: "true"),
        LanguageRow(language: "json", lineComment: [], blockComment: false, string: "\"s\"", keyword: "null"),
        LanguageRow(language: "sql", lineComment: ["--"], blockComment: true, string: "'s'", keyword: "from"),
    ])
    func everyLanguageHighlightsCommentsStringsAndKeywords(_ row: LanguageRow) throws {
        for marker in row.lineComment {
            let source = "\(row.keyword) \(marker) note \(row.string)"
            let pieces = try Self.tokens(row.language, source)
            #expect(pieces == [Piece(.codeKeyword, row.keyword), Self.comment("\(marker) note \(row.string)")])
        }
        if row.blockComment {
            #expect(
                try Self.tokens(row.language, ["a /* x", row.string, "*/ \(row.keyword)"])
                    == [
                        Self.comment("/* x"), Self.comment(row.string), Self.comment("*/"),
                        Piece(.codeKeyword, row.keyword),
                    ]
            )
        } else {
            #expect(try Self.tokens(row.language, "/* x */").filter { $0.kind == .codeComment }.isEmpty)
        }
        #expect(
            try Self.tokens(row.language, "\(row.keyword) \(row.string)")
                == [Piece(.codeKeyword, row.keyword), Self.string(row.string)]
        )
    }

    private static func expectOrderedTokensInsideLines(
        _ language: String,
        bytes: [UInt8],
        ranges: [Range<Int>]
    ) throws {
        let resolved = try #require(CodeLanguage.named(ArraySlice(Array(language.utf8))))
        let tokens = CodeHighlighter(language: resolved).tokens(in: bytes, lines: ranges)
        #expect(!tokens.isEmpty)
        var cursor = 0
        var previousEnd = 0
        for token in tokens {
            while ranges[cursor].upperBound < token.range.upperBound {
                cursor += 1
            }
            #expect(ranges[cursor].contains(token.range.lowerBound))
            #expect(token.range.lowerBound >= previousEnd)
            #expect(token.range.lowerBound < token.range.upperBound)
            previousEnd = token.range.upperBound
        }
    }

    @Test(arguments: ["swift", "js", "py", "sql", "sh"])
    func hostileInputKeepsTokensInsideTheirLines(language: String) throws {
        let fragments = ["\"", "'", "`", "/*", "//", "#", "\"\"\"", "\\", "--"]
        var bytes: [UInt8] = []
        var ranges: [Range<Int>] = []
        var index = 0
        while bytes.count < 1 << 20 {
            if !bytes.isEmpty {
                bytes.append(UInt8(ascii: "\n"))
            }
            let start = bytes.count
            bytes.append(contentsOf: Array((fragments[index % fragments.count] + "\\").utf8))
            ranges.append(start..<bytes.count)
            index += 1
        }
        try Self.expectOrderedTokensInsideLines(language, bytes: bytes, ranges: ranges)
    }

    @Test(arguments: [("swift", "\"a"), ("js", "`a"), ("py", "\"\"\"a"), ("sql", "/* a"), ("go", "/* a")])
    func aHugeLineWithAnUnterminatedConstructStaysInsideItsRange(language: String, opening: String) throws {
        let bytes = Array((opening + String(repeating: "x 1 \\", count: 1 << 18)).utf8)
        try Self.expectOrderedTokensInsideLines(language, bytes: bytes, ranges: [0..<bytes.count])
    }
}
