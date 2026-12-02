import Testing

@testable import EMinorCore

struct CodeLanguageTests {
    private static func word(_ text: String) -> ArraySlice<UInt8> {
        ArraySlice(Array(text.utf8))
    }

    private static func hasKeyword(_ language: CodeLanguage, _ keyword: String) -> Bool {
        language.keywords.contains(word(keyword))
    }

    @Test(arguments: [
        ("swift", "Swift"), ("go", "Go"), ("golang", "Go"),
        ("javascript", "JavaScript"), ("js", "JavaScript"), ("jsx", "JavaScript"),
        ("typescript", "TypeScript"), ("ts", "TypeScript"), ("tsx", "TypeScript"),
        ("php", "PHP"), ("python", "Python"), ("py", "Python"),
        ("sh", "Shell"), ("shell", "Shell"), ("bash", "Shell"), ("zsh", "Shell"), ("fish", "Shell"),
        ("yaml", "YAML"), ("yml", "YAML"), ("json", "JSON"), ("sql", "SQL"),
    ])
    func aliasResolvesToLanguage(alias: String, name: String) {
        #expect(CodeLanguage.named(Self.word(alias))?.name == name)
    }

    @Test(arguments: [("Go", "Go"), ("GOLANG", "Go"), ("Py", "Python"), ("SQL", "SQL"), ("Swift", "Swift")])
    func lookupIgnoresASCIICase(alias: String, name: String) {
        #expect(CodeLanguage.named(Self.word(alias))?.name == name)
    }

    @Test(arguments: ["rust", "", "g", "golangs", "gо", "ſql", "pythοn", "js\0"])
    func unknownEmptyAndNonASCIIWordsHaveNoLanguage(text: String) {
        #expect(CodeLanguage.named(Self.word(text)) == nil)
    }

    @Test
    func noAliasBelongsToTwoLanguages() {
        let aliases = CodeLanguage.all.flatMap(\.aliases)
        #expect(Set(aliases).count == aliases.count)
        #expect(CodeLanguage.all.count == 10)
    }

    @Test(arguments: [
        ("Swift", ["func", "let", "async", "await", "some", "any", "nil", "true", "self"]),
        ("Go", ["func", "chan", "defer", "range", "nil", "true", "false"]),
        ("JavaScript", ["function", "const", "let", "async", "await", "null", "undefined", "true"]),
        ("TypeScript", ["function", "const", "type", "interface", "readonly", "null"]),
        ("PHP", ["function", "foreach", "echo", "namespace", "null", "true", "false"]),
        ("Python", ["def", "lambda", "None", "True", "False", "self", "yield"]),
        ("Shell", ["if", "fi", "then", "done", "export", "local"]),
        ("YAML", ["true", "false", "null"]),
        ("JSON", ["true", "false", "null"]),
        ("SQL", ["select", "from", "where", "join", "null", "true"]),
    ])
    func keywordSetHasSpotChecks(name: String, expected: [String]) throws {
        let language = try #require(CodeLanguage.all.first { $0.name == name })
        for keyword in expected {
            #expect(Self.hasKeyword(language, keyword), "\(name) lacks \(keyword)")
        }
    }

    @Test(arguments: [
        ("Swift", ["interface", "function", "def", "None", "select"]),
        ("Go", ["let", "function", "def", "class", "None"]),
        ("JavaScript", ["interface", "func", "def", "readonly", "echo"]),
        ("TypeScript", ["func", "def", "echo"]),
        ("PHP", ["func", "def", "let"]),
        ("Python", ["func", "function", "let", "null", "nil"]),
        ("Shell", ["func", "def", "null"]),
        ("YAML", ["if", "func", "None", "nil"]),
        ("JSON", ["if", "func", "None", "nil", "undefined"]),
        ("SQL", ["func", "let", "def", "function"]),
    ])
    func keywordSetExcludesOtherLanguagesWords(name: String, absent: [String]) throws {
        let language = try #require(CodeLanguage.all.first { $0.name == name })
        for keyword in absent {
            #expect(!Self.hasKeyword(language, keyword), "\(name) has \(keyword)")
        }
    }

    // The shell entry also serves fish, so fish's block words are keywords (D52)
    @Test(arguments: ["end", "begin", "and", "or", "not"])
    func shellKeywordsIncludeFishBlockWords(word: String) throws {
        let shell = try #require(CodeLanguage.named(Self.word("sh")))
        let fish = try #require(CodeLanguage.named(Self.word("fish")))
        #expect(Self.hasKeyword(shell, word))
        #expect(shell.name == fish.name)
    }

    @Test
    func keywordsAreCaseSensitiveExceptSQL() throws {
        let python = try #require(CodeLanguage.named(Self.word("py")))
        #expect(!Self.hasKeyword(python, "none"))
        #expect(Self.hasKeyword(python, "None"))
        #expect(CodeLanguage.all.filter(\.isCaseInsensitive).map(\.name) == ["SQL"])
    }

    @Test
    func longestKeywordLengthCoversEveryKeyword() {
        for language in CodeLanguage.all {
            #expect(language.keywords.allSatisfy { $0.count <= language.longestKeywordLength })
        }
    }

    @Test
    func sqlKeywordsAreStoredLowercase() throws {
        let sql = try #require(CodeLanguage.named(Self.word("sql")))
        #expect(sql.keywords.allSatisfy { $0.allSatisfy { $0 < 0x41 || $0 > 0x5A } })
    }
}
