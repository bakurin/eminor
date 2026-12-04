import Foundation
import Testing

@testable import EMinorCore

struct MarkdownStylerCodeBlockTests {
    typealias Piece = MarkdownStylerBlockTests.Piece
    typealias Case = MarkdownStylerBlockTests.Case

    private func pieces(_ body: String) -> [Piece] {
        let nsBody = body as NSString
        return MarkdownStyler().style(body).runs
            .filter { !$0.kinds.isEmpty }
            .map { Piece($0.kinds, nsBody.substring(with: $0.range)) }
    }

    private static let codeSyntax: SpanKinds = [.codeBlock, .syntax]
    private static let quotedCodeSyntax: SpanKinds = [.blockquote, .codeBlock, .syntax]

    @Test(arguments: [
        Case(
            "```swift\ncode\n```\nafter",
            [Piece(codeSyntax, "```swift"), Piece(.codeBlock, "code"), Piece(codeSyntax, "```")]
        ),
        Case("~~~\nx\n~~~", [Piece(codeSyntax, "~~~"), Piece(.codeBlock, "x"), Piece(codeSyntax, "~~~")]),
        Case("````\nx\n````", [Piece(codeSyntax, "````"), Piece(.codeBlock, "x"), Piece(codeSyntax, "````")]),
        Case(
            "```\ncode\nmore",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "code"), Piece(.codeBlock, "more")]
        ),
        Case("```", [Piece(codeSyntax, "```")]),
        Case(
            "```\na\n\nb\n```",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "a"), Piece(.codeBlock, "b"), Piece(codeSyntax, "```")]
        ),
        Case(
            "  ```\n  code\n  ```",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "  code"), Piece(.codeBlock, "  "), Piece(codeSyntax, "```")]
        ),
        Case("para\n\n    code\n    more", [Piece(.codeBlock, "    code"), Piece(.codeBlock, "    more")]),
        Case("\tcode", [Piece(.codeBlock, "\tcode")]),
        Case("    ```\n    x", [Piece(.codeBlock, "    ```"), Piece(.codeBlock, "    x")]),
        Case("```\n``\n```", [Piece(codeSyntax, "```"), Piece(.codeBlock, "``"), Piece(codeSyntax, "```")]),
    ])
    func codeBlocks(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test(arguments: [
        "> ```py\n> x\nafter",
        ">\t```py\n> x\nafter",
        "- ```py\n  x\n- if b",
        "- ```py\n  x\n\n  y\n\nafter",
        ">\t```\n> x\nafter",
        "- a\n\n\t```\n\tx\n- b",
    ])
    func blockEndsAtItsContainer(_ body: String) {
        let lastLine = String(body.split(separator: "\n", omittingEmptySubsequences: false).last ?? "")
        let nsBody = body as NSString
        let lastLineStart = nsBody.length - (lastLine as NSString).length
        let runs = MarkdownStyler().style(body).runs.filter { $0.range.location >= lastLineStart }
        #expect(runs.allSatisfy { !$0.kinds.contains(.codeBlock) })
    }

    @Test(arguments: [
        Case(
            "-\t```py\n\tx\n\t```\nafter",
            [
                Piece(.listMarker, "-"), Piece(codeSyntax, "```py"), Piece(.codeBlock, "\tx"), Piece(.codeBlock, "\t"),
                Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "```\nx\n    ```",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "x"), Piece(.codeBlock, "    ```")]
        ),
        Case("```\n```", [Piece(codeSyntax, "```"), Piece(codeSyntax, "```")]),
        Case("```\r\nx\r\n```\r\n", [Piece(codeSyntax, "```"), Piece(.codeBlock, "x"), Piece(codeSyntax, "```")]),
        Case(
            "-\t```\n\tx\n\t```\nafter",
            [
                Piece(.listMarker, "-"), Piece(codeSyntax, "```"), Piece(.codeBlock, "\tx"), Piece(.codeBlock, "\t"),
                Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "- a\n\n\t```\n\tx\n\t```",
            [
                Piece(.listMarker, "-"), Piece(codeSyntax, "```"), Piece(.codeBlock, "\tx"), Piece(.codeBlock, "\t"),
                Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "-    ```\n     x\n     ```",
            [
                Piece(.listMarker, "-"), Piece(codeSyntax, "```"), Piece(.codeBlock, "     x"),
                Piece(.codeBlock, "     "), Piece(codeSyntax, "```"),
            ]
        ),
        Case("\t```\n\tx", [Piece(.codeBlock, "\t```"), Piece(.codeBlock, "\tx")]),
        Case(
            "- a\n\n      ```\n      x",
            [Piece(.listMarker, "-"), Piece(.codeBlock, "      ```"), Piece(.codeBlock, "      x")]
        ),
        Case(
            "> ```py\n> x\n    ```",
            [
                Piece([.blockquote, .syntax], ">"), Piece(.blockquote, " "), Piece(quotedCodeSyntax, "```py"),
                Piece(quotedCodeSyntax, ">"), Piece([.blockquote, .codeBlock], " x"), Piece(.codeBlock, "    ```"),
            ]
        ),
        Case("\0   ```\nx", [Piece(codeSyntax, "```")]),
        Case("\r   ```\nx", [Piece(codeSyntax, "```")]),
    ])
    func fenceEdges(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    // MARK: Highlighting

    private static let keyword: SpanKinds = [.codeBlock, .codeKeyword]
    private static let string: SpanKinds = [.codeBlock, .codeString]
    private static let number: SpanKinds = [.codeBlock, .codeNumber]
    private static let comment: SpanKinds = [.codeBlock, .codeComment]
    private static let code = SpanKinds.codeBlock

    @Test(arguments: [
        Case(
            "```go\nfunc a() {}\nx := \"s\" // c\n```",
            [
                Piece(codeSyntax, "```go"), Piece(keyword, "func"), Piece(code, " a() {}"), Piece(code, "x := "),
                Piece(string, "\"s\""), Piece(code, " "), Piece(comment, "// c"), Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "~~~py\nif x: 1\n~~~",
            [
                Piece(codeSyntax, "~~~py"), Piece(keyword, "if"), Piece(code, " x: "), Piece(number, "1"),
                Piece(codeSyntax, "~~~"),
            ]
        ),
        Case(
            "```js {.x}\nlet a\n```",
            [Piece(codeSyntax, "```js {.x}"), Piece(keyword, "let"), Piece(code, " a"), Piece(codeSyntax, "```")]
        ),
        Case(
            "```js{1,3}\nlet a\n```",
            [Piece(codeSyntax, "```js{1,3}"), Piece(keyword, "let"), Piece(code, " a"), Piece(codeSyntax, "```")]
        ),
        Case(
            "```js\tx\nlet a\n```",
            [Piece(codeSyntax, "```js\tx"), Piece(keyword, "let"), Piece(code, " a"), Piece(codeSyntax, "```")]
        ),
        Case(
            "```Go\nfunc\n```",
            [Piece(codeSyntax, "```Go"), Piece(keyword, "func"), Piece(codeSyntax, "```")]
        ),
        Case(
            "```rust\nfn 1 \"a\"\n```",
            [Piece(codeSyntax, "```rust"), Piece(code, "fn 1 \"a\""), Piece(codeSyntax, "```")]
        ),
        Case("```\nfunc 1\n```", [Piece(codeSyntax, "```"), Piece(code, "func 1"), Piece(codeSyntax, "```")]),
        Case(
            "```{python}\nif 1\n```",
            [Piece(codeSyntax, "```{python}"), Piece(code, "if 1"), Piece(codeSyntax, "```")]
        ),
        Case(
            "``` {js}\nlet a\n```",
            [Piece(codeSyntax, "``` {js}"), Piece(code, "let a"), Piece(codeSyntax, "```")]
        ),
        Case(
            "````js\nlet a\n````",
            [Piece(codeSyntax, "````js"), Piece(keyword, "let"), Piece(code, " a"), Piece(codeSyntax, "````")]
        ),
        Case("    func 1\n", [Piece(code, "    func 1")]),
        Case(
            "`func 1`",
            [
                Piece([.inlineCode, .syntax], "`"), Piece(.inlineCode, "func 1"),
                Piece([.inlineCode, .syntax], "`"),
            ]
        ),
    ])
    func highlightsFencedBlocks(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test(arguments: [
        Case(
            "```py\na\u{0} = 'b'\n```",
            [
                Piece(codeSyntax, "```py"), Piece(code, "a\u{0} = "), Piece(string, "'b'"),
                Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "```py\nx\r'y'\n```",
            [Piece(codeSyntax, "```py"), Piece(code, "x\r"), Piece(string, "'y'"), Piece(codeSyntax, "```")]
        ),
        Case(
            "  ```go\n      return\n  ```",
            [
                Piece(codeSyntax, "```go"), Piece(code, "      "), Piece(keyword, "return"), Piece(code, "  "),
                Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "```sh\n>x\n```",
            [Piece(codeSyntax, "```sh"), Piece(code, ">x"), Piece(codeSyntax, "```")]
        ),
        Case(
            "```go\n/* a\n```\nafter */",
            [Piece(codeSyntax, "```go"), Piece(comment, "/* a"), Piece(codeSyntax, "```")]
        ),
        Case(
            "```py\n\"\"\"a\nb",
            [Piece(codeSyntax, "```py"), Piece(string, "\"\"\"a"), Piece(string, "b")]
        ),
        Case(
            "```go\r\nfunc 'é' \"日本\"\r\n```\r\n",
            [
                Piece(codeSyntax, "```go"), Piece(keyword, "func"), Piece(code, " "), Piece(string, "'é'"),
                Piece(code, " "), Piece(string, "\"日本\""), Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "```go\r\n// c\r\n/* a\r\nb */\r\n```",
            [
                Piece(codeSyntax, "```go"), Piece(comment, "// c"), Piece(comment, "/* a"), Piece(comment, "b */"),
                Piece(codeSyntax, "```"),
            ]
        ),
        Case(
            "é 😀\n```go\nvar é = \"😀\"\n```",
            [
                Piece(codeSyntax, "```go"), Piece(keyword, "var"), Piece(code, " é = "), Piece(string, "\"😀\""),
                Piece(codeSyntax, "```"),
            ]
        ),
    ])
    func highlightsTrickyContent(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test(arguments: [
        "```go\r\n// c\r\n/* a\r\nb */\r\n```",
        "```py\r\n\"\"\"a\r\n\r\nb\"\"\"\r\n```",
        "```js\r\n`a\r\nb`\r\n```",
    ])
    func highlightedRunsNeverContainACarriageReturnInCRLFBlocks(_ body: String) {
        let highlighted = pieces(body).filter {
            !$0.kinds.isDisjoint(with: [.codeString, .codeKeyword, .codeNumber, .codeComment])
        }
        #expect(!highlighted.isEmpty)
        #expect(highlighted.allSatisfy { !$0.text.contains("\r") })
    }

    @Test(arguments: [
        Case(
            "> ```py\n> \"\"\"a\n> b\"\"\"\n> ```",
            [Piece(string, "\"\"\"a"), Piece(string, "b\"\"\"")]
        ),
        Case(
            "> ```py\n> '''\n>\n> x\n> '''\n> ```",
            [Piece(string, "'''"), Piece(string, "x"), Piece(string, "'''")]
        ),
        Case(
            "-\t```py\n\tx = 1\n\t```",
            [Piece(number, "1")]
        ),
    ])
    func highlightsInContainers(_ example: Case) {
        let highlighted = pieces(example.body).filter {
            !$0.kinds.isDisjoint(with: [.codeString, .codeKeyword, .codeNumber, .codeComment])
        }
        #expect(highlighted.map(\.text) == example.expected.map(\.text))
        #expect(
            highlighted.map { $0.kinds.intersection([.codeString, .codeNumber]) }
                == example.expected.map { $0.kinds.subtracting(.codeBlock) }
        )
    }

    @Test(arguments: [
        "> ```py\n> x = 1\nif y",
        "- ```py\n  x = 1\n- if b",
    ])
    func highlightedBlockEndsAtItsContainer(_ body: String) {
        let lastLine = String(body.split(separator: "\n", omittingEmptySubsequences: false).last ?? "")
        let nsBody = body as NSString
        let lastLineStart = nsBody.length - (lastLine as NSString).length
        let runs = MarkdownStyler().style(body).runs.filter { $0.range.location >= lastLineStart }
        #expect(runs.allSatisfy { $0.kinds.isDisjoint(with: [.codeBlock, .codeKeyword, .codeNumber]) })
    }

    @Test func listItemStringKeepsAnEmptyLine() {
        let body = "- ```py\n  '''a\n\n  b'''\n  ```"
        let strings = pieces(body).filter { $0.kinds == Self.string }.map(\.text)
        #expect(strings == ["'''a", "b'''"])
    }

    @Test(arguments: [
        ("> > ```sh\n> > echo 'a'\n> > ```", ["'a'"]),
        ("```py\n>  x = 'a'\n```", ["'a'"]),
        ("> ```py\n>  x = 'a'\n> ```", ["'a'"]),
        ("   > ```py\n   > x = 'a'\n   > ```", ["'a'"]),
    ])
    func containerPrefixesAreNeverHighlighted(_ body: String, _ expected: [String]) {
        let highlighted = pieces(body).filter { !$0.kinds.isDisjoint(with: [.codeString, .codeKeyword, .codeNumber]) }
        #expect(highlighted.map(\.text) == expected)
    }
}
