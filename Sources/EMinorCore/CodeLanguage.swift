import Foundation

struct CodeLanguage: Sendable {
    enum EscapeStyle: Sendable {
        case backslash
        case doubledDelimiter
        case none
    }

    struct StringRule: Sendable {
        let delimiter: [UInt8]
        let escape: EscapeStyle
        let spansLines: Bool
        let needsNonWordBefore: Bool

        init(
            _ delimiter: String,
            escape: EscapeStyle = .backslash,
            spansLines: Bool = false,
            needsNonWordBefore: Bool = false
        ) {
            self.delimiter = Array(delimiter.utf8)
            self.escape = escape
            self.spansLines = spansLines
            self.needsNonWordBefore = needsNonWordBefore
        }
    }

    struct BlockComment: Sendable {
        let open: [UInt8]
        let close: [UInt8]

        init(open: String, close: String) {
            self.open = Array(open.utf8)
            self.close = Array(close.utf8)
        }
    }

    let name: String
    let aliases: [String]
    let lineComments: [[UInt8]]
    let blockComment: BlockComment?
    let stringRules: [StringRule]
    let keywords: Set<ArraySlice<UInt8>>
    let isCaseInsensitive: Bool
    let needsSpaceBeforeHash: Bool
    let longestKeywordLength: Int

    private init(
        name: String,
        aliases: [String],
        lineComments: [String],
        blockComment: BlockComment? = nil,
        stringRules: [StringRule],
        keywords: String,
        isCaseInsensitive: Bool = false,
        needsSpaceBeforeHash: Bool = false
    ) {
        self.name = name
        self.aliases = aliases
        self.lineComments = lineComments.map { Array($0.utf8) }
        self.blockComment = blockComment
        self.stringRules = stringRules
        let words = keywords.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { Array($0.utf8) }
        self.keywords = Set(words.map { ArraySlice($0) })
        self.isCaseInsensitive = isCaseInsensitive
        self.needsSpaceBeforeHash = needsSpaceBeforeHash
        self.longestKeywordLength = words.map(\.count).max() ?? 0
    }

    // Matched case-insensitively for ASCII; nil for an unknown, empty or non-ASCII word
    static func named(_ word: ArraySlice<UInt8>) -> CodeLanguage? {
        guard !word.isEmpty, word.allSatisfy({ $0 < 0x80 }) else { return nil }
        let lowered = word.map(CharacterClass.asciiLowercased)
        return byAlias[String(decoding: lowered, as: UTF8.self)]
    }

    static let all: [CodeLanguage] = [swift, go, javascript, typescript, php, python, shell, yaml, json, sql]

    private static let byAlias: [String: CodeLanguage] = {
        var table: [String: CodeLanguage] = [:]
        for language in all {
            for alias in language.aliases {
                table[alias] = language
            }
        }
        return table
    }()
}

extension CodeLanguage {
    private static let slashComment = BlockComment(open: "/*", close: "*/")

    private static let scriptStrings = [
        StringRule("`", spansLines: true),
        StringRule("\""),
        StringRule("'"),
    ]

    private static let scriptKeywords = """
        break case catch class const continue debugger default delete do else export extends false finally for \
        function if import in instanceof let new null return super switch this throw true try typeof var void \
        while with yield async await of static get set undefined from as
        """

    static let swift = CodeLanguage(
        name: "Swift",
        aliases: ["swift"],
        lineComments: ["//"],
        blockComment: slashComment,
        stringRules: [StringRule("\"\"\"", spansLines: true), StringRule("\"")],
        keywords: """
            actor any as associatedtype async await break case catch class continue default defer deinit do else \
            enum extension fallthrough false fileprivate final for func guard if import in indirect init inout \
            internal is let nil nonisolated open operator override private protocol public repeat rethrows return \
            self Self some static struct subscript super switch throw throws true try typealias var where while
            """
    )

    static let go = CodeLanguage(
        name: "Go",
        aliases: ["go", "golang"],
        lineComments: ["//"],
        blockComment: slashComment,
        stringRules: [
            StringRule("`", escape: .none, spansLines: true),
            StringRule("\""),
            StringRule("'"),
        ],
        keywords: """
            break case chan const continue default defer else fallthrough for func go goto if import interface map \
            package range return select struct switch type var true false nil iota
            """
    )

    static let javascript = CodeLanguage(
        name: "JavaScript",
        aliases: ["javascript", "js", "jsx"],
        lineComments: ["//"],
        blockComment: slashComment,
        stringRules: scriptStrings,
        keywords: scriptKeywords
    )

    static let typescript = CodeLanguage(
        name: "TypeScript",
        aliases: ["typescript", "ts", "tsx"],
        lineComments: ["//"],
        blockComment: slashComment,
        stringRules: scriptStrings,
        keywords: scriptKeywords + " " + """
            type interface readonly enum implements namespace declare abstract private protected public keyof \
            infer is satisfies never unknown any
            """
    )

    static let php = CodeLanguage(
        name: "PHP",
        aliases: ["php"],
        lineComments: ["//", "#"],
        blockComment: slashComment,
        stringRules: [StringRule("\""), StringRule("'")],
        keywords: """
            abstract and array as break callable case catch class clone const continue declare default do echo else \
            elseif empty enddeclare endfor endforeach endif endswitch endwhile enum extends false final finally fn \
            for foreach function global goto if implements include include_once instanceof insteadof interface isset \
            list match namespace new null or print private protected public readonly require require_once return \
            static switch throw trait true try unset use var while xor yield
            """
    )

    static let python = CodeLanguage(
        name: "Python",
        aliases: ["python", "py"],
        lineComments: ["#"],
        stringRules: [
            StringRule("\"\"\"", spansLines: true),
            StringRule("'''", spansLines: true),
            StringRule("\""),
            StringRule("'"),
        ],
        keywords: """
            False None True and as assert async await break class continue def del elif else except finally for from \
            global if import in is lambda nonlocal not or pass raise return try while with yield self match case
            """
    )

    static let shell = CodeLanguage(
        name: "Shell",
        aliases: ["sh", "shell", "bash", "zsh", "fish"],
        lineComments: ["#"],
        stringRules: [StringRule("\""), StringRule("'", escape: .none, needsNonWordBefore: true)],
        keywords: """
            if then else elif fi for while until do done case esac in function select time return break continue \
            exit export local readonly declare unset set shift source alias true false end begin and or not
            """,
        needsSpaceBeforeHash: true
    )

    static let yaml = CodeLanguage(
        name: "YAML",
        aliases: ["yaml", "yml"],
        lineComments: ["#"],
        stringRules: [
            StringRule("\""),
            StringRule("'", escape: .doubledDelimiter, needsNonWordBefore: true),
        ],
        keywords: "true false null",
        needsSpaceBeforeHash: true
    )

    static let json = CodeLanguage(
        name: "JSON",
        aliases: ["json"],
        lineComments: [],
        stringRules: [StringRule("\"")],
        keywords: "true false null"
    )

    static let sql = CodeLanguage(
        name: "SQL",
        aliases: ["sql"],
        lineComments: ["--"],
        blockComment: slashComment,
        stringRules: [StringRule("'", escape: .doubledDelimiter)],
        keywords: """
            add all alter and any as asc between by case cast check column commit constraint create cross database \
            default delete desc distinct drop else end exists false foreign from full group having in index inner \
            insert into is join key left like limit not null offset on or order outer primary references right \
            rollback select set table then true union unique update values view when where with
            """,
        isCaseInsensitive: true
    )
}
