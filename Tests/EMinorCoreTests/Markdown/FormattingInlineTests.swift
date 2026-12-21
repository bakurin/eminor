import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FormattingInlineTests {
    typealias Case = FormattingBlockTests.Case

    private static func make(_ name: String, _ command: FormatCommand, _ input: String, _ output: String?) -> Case {
        Case(name: name, command: command, input: input, output: output)
    }

    static let wrapCases: [Case] = [
        make("wraps a selection in bold", .bold, "a «b» c", "a **«b»** c"),
        make("wraps in italic", .italic, "a «b» c", "a *«b»* c"),
        make("wraps in strikethrough", .strikethrough, "a «b» c", "a ~~«b»~~ c"),
        make("spaces at the ends stay outside", .bold, "a« b »c", "a« **b** »c"),
        make("a selection of the whole line", .bold, "«word»", "**«word»**"),
        make("lines are wrapped one by one", .bold, "«a\nb»", "**«a**\n**b»**"),
        make("blank lines are skipped", .bold, "«a\n\nb»", "**«a**\n\n**b»**"),
        make("CRLF lines", .bold, "«a\r\nb»", "**«a**\r\n**b»**"),
        make("list markers stay outside", .bold, "- «a\n- b»", "- **«a**\n- **b»**"),
        make("a task checkbox stays outside", .bold, "- [ ] «a»", "- [ ] **«a»**"),
        make("a heading marker stays outside", .italic, "# «a»", "# *«a»*"),
        make("a quote marker stays outside", .bold, "> > «a»", "> > **«a»**"),
        make("a numbered marker stays outside", .bold, "1. «a\n2. b»", "1. **«a**\n2. **b»**"),
        make("emoji", .bold, "😀 «b»", "😀 **«b»**"),
        make("a table line is skipped", .bold, "«x\n| a |\n|---|\n| b |»", "**«x**\n| a |\n|---|\n| b |»"),
        make("a line of code is skipped", .bold, "«x\n\n    y»", "**«x**\n\n    y»"),
        make("only spaces selected is unavailable", .bold, "a«  »b", nil),
        make("only blank lines selected is unavailable", .bold, "«\n\n»", nil),
    ]

    @Test(arguments: wrapCases)
    func wraps(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    static let removeCases: [Case] = [
        make("removes bold around a selection", .bold, "**«b»**", "«b»"),
        make("removes bold with the cursor inside", .bold, "**b‸c**", "b‸c"),
        make("removes bold with the cursor at the end", .bold, "**bc**‸", "bc‸"),
        make("removes a whole element selected", .bold, "«**b**»", "«b»"),
        make("removes underscore bold", .bold, "__«b»__", "«b»"),
        make("removes asterisk italic", .italic, "*a‸*", "a‸"),
        make("removes underscore italic", .italic, "_a‸_", "a‸"),
        make("removes strikethrough", .strikethrough, "~~«b»~~", "«b»"),
        make("removes single-tilde strikethrough", .strikethrough, "~«b»~", "«b»"),
        make("removes from the whole element for a part selected", .bold, "**a «b» c**", "a «b» c"),
        make("removes inside a heading", .bold, "# **a‸**", "# a‸"),
        make("removes across lines", .bold, "**«a\nb»**", "«a\nb»"),
        make("each selected line formatted", .bold, "«**a**\n**b**»", "«a\nb»"),
        make("removes bold inside italic", .bold, "***a‸***", "*a‸*"),
        make("removes italic inside bold", .italic, "***a‸***", "**a‸**"),
    ]

    @Test(arguments: removeCases)
    func removes(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    static let emptyPairCases: [Case] = [
        make("inserts an empty bold pair", .bold, "a‸", "a**‸**"),
        make("inserts an empty italic pair", .italic, "a ‸ b", "a *‸* b"),
        make("inserts an empty strikethrough pair", .strikethrough, "‸", "~~‸~~"),
        make("inserts an empty code pair", .inlineCode, "‸", "`‸`"),
        make("repeat removes the empty bold pair", .bold, "a**‸**", "a‸"),
        make("repeat removes the empty strikethrough pair", .strikethrough, "a~~‸~~", "a‸"),
        make("repeat removes the empty code pair", .inlineCode, "`‸`", "‸"),
        make("an empty pair stays out of the heading marker", .bold, "#‸ a", "# **‸**a"),
    ]

    @Test(arguments: emptyPairCases)
    func emptyPairs(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    static let nestingCases: [Case] = [
        make("bold inside italic", .bold, "*a «b» c*", "*a **«b»** c*"),
        make("italic inside bold", .italic, "**a «b» c**", "**a *«b»* c**"),
        make("a link inside bold", .bold, "[«a»](u)", "[**«a»**](u)"),
        make("gap 2: same format partly selected", .bold, "«a **b»** c", "**«a b»** c"),
        make("gap 2: same format partly selected at the end", .bold, "a **«b** c»", "a **«b c»**"),
        make("gap 2: the whole element inside the selection", .bold, "«a **b** c»", "**«a b c»**"),
        make("gap 2: italic with underscores", .italic, "a _«b_ c»", "a *«b c»*"),
        make("gap 3: another format partly selected", .bold, "a *b «c* d»", "a ***b «c* d»**"),
        make("gap 3: another format selected from its start", .bold, "a «*b* c»", "a **«*b* c»**"),
        make("gap 3: a link partly selected", .bold, "«a [b»](u) c", "**«a [b»](u)** c"),
        make("gap 3: inline code partly selected", .bold, "a «b `c» d`", "a **«b `c» d`**"),
        make("gap 3: a selection holding a marker of its own element", .italic, "a «**b» c**", "a *«**b» c***"),
    ]

    @Test(arguments: nestingCases)
    func nests(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    static let codeCases: [Case] = [
        make("wraps in backticks", .inlineCode, "a «b» c", "a `«b»` c"),
        make("a longer run when the text has backticks", .inlineCode, "«a`b»", "``«a`b»``"),
        make("a longer run than the longest inside", .inlineCode, "«a``b»", "```«a``b»```"),
        make("gap 6: padding when the text starts with a backtick", .inlineCode, "«`b»", "`` «`b» ``"),
        make("gap 6: padding when the text ends with a backtick", .inlineCode, "«b`»", "`` «b`» ``"),
        make("gap 6: removal strips the padding", .inlineCode, "`` `b‸ ``", "`b‸"),
        make("removes inside inline code", .inlineCode, "a `co‸de` b", "a co‸de b"),
        make("removes with the whole span selected", .inlineCode, "«`code`»", "«code»"),
        make("keeps spaces of its own", .inlineCode, "` a ‸`", " a ‸"),
        make("inside bold", .inlineCode, "**«b»**", "**`«b»`**"),
        make("lines are wrapped one by one", .inlineCode, "«a\nb»", "`«a`\n`b»`"),
        make("bold is unavailable in an html block", .bold, "<div>\nco«de»\n</div>", nil),
        make("bold is unavailable in an html comment", .bold, "<!--\nco«de»\n-->", nil),
        make("bold works after an html block", .bold, "<div>\n\nco«de»", "<div>\n\nco**«de»**"),
        make("an emoji selection", .bold, "a «😀» b", "a **«😀»** b"),
        make("a family sequence", .italic, "«👨‍👩‍👧 x»", "*«👨‍👩‍👧 x»*"),
        make("a combining mark", .bold, "caf«e\u{301}» x", "caf**«e\u{301}»** x"),
        make("an emoji before the selection", .bold, "😀 «b»", "😀 **«b»**"),
        make("code span around an emoji", .inlineCode, "«😀»", "`«😀»`"),
        make("a link label with an emoji", .link, "«😀 b»", "[😀 b](‸)"),
        make("punctuation inside a word cannot be bold", .bold, "a«(foo)»b", nil),
        make("punctuation next to a space can be bold", .bold, "a «(foo)» b", "a **«(foo)»** b"),
        make("punctuation next to punctuation can be bold", .italic, "(«(foo)»)", "(*«(foo)»*)"),
        make("a link label with a lone bracket is unavailable", .link, "a «b]» c", nil),
        make("a link label with balanced brackets", .link, "a «[b]» c", "a [[b]](‸) c"),
        make("bold is unavailable inside inline code", .bold, "a `co‸de` b", nil),
        make("italic is unavailable inside inline code", .italic, "a `«co»de` b", nil),
        make("link is unavailable inside inline code", .link, "a `co‸de` b", nil),
        make("the cursor at the edge of inline code is outside it", .bold, "a `code`‸ b", "a `code`**‸** b"),
    ]

    @Test(arguments: codeCases)
    func inlineCode(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    static let linkCases: [Case] = [
        make("wraps a selection", .link, "«ab»", "[ab](‸)"),
        make("spaces stay outside", .link, "a« b »c", "a [b](‸) c"),
        make("an empty link", .link, "a‸", "a[‸]()"),
        make("an empty link on an empty note", .link, "‸", "[‸]()"),
        make("selects the destination", .link, "[a‸b](http://x.com)", "[ab](«http://x.com»)"),
        make("selects the destination from its edge", .link, "[ab](http://x.com)‸", "[ab](«http://x.com»)"),
        make("an empty destination puts the cursor between the parentheses", .link, "[a‸]()", "[a](‸)"),
        make("a destination with a title", .link, "[a‸](http://x.com \"t\")", "[a](«http://x.com» \"t\")"),
        make("a destination in angle brackets", .link, "[a‸](<a b>)", "[a](<«a b»>)"),
        make("an image selects its destination", .link, "![al‸t](u)", "![alt](«u»)"),
        make("a link in a list item", .link, "- [a‸](u)", "- [a](«u»)"),
        make(
            "selects the label of a full reference link",
            .link,
            "[text‸][ref]\n\n[ref]: u",
            "[text][«ref»]\n\n[ref]: u"
        ),
        make(
            "selects the text of a collapsed reference link",
            .link,
            "[text‸][]\n\n[text]: u",
            "[«text»][]\n\n[text]: u"
        ),
        make("selects the label of a shortcut reference link", .link, "[re‸f]\n\n[ref]: u", "[«ref»]\n\n[ref]: u"),
        make("selects the URL of an autolink", .link, "<http://x.com‸>", "<«http://x.com»>"),
        make("a selection partly in a link is unavailable", .link, "«a [b»](u) c", nil),
        make("several lines are unavailable", .link, "«a\nb»", nil),
        make("a selection holding a link is unavailable", .link, "«a [b](u) c»", nil),
        make("in a code block is unavailable", .link, "```\nco‸de\n```", nil),
        make("in a table is unavailable", .link, "| a |\n|---|\n| «b» |", nil),
    ]

    @Test(arguments: linkCases)
    func links(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    static let unavailableCases: [Case] = [
        make("in a fenced block", .bold, "```\nco‸de\n```", nil),
        make("in indented code", .bold, "text\n\n    co‸de", nil),
        make("a selection inside a fence", .italic, "```\n«co»de\n```", nil),
        make("in a table", .bold, "| a |\n|---|\n| «b» |", nil),
        make("inline code in a fence", .inlineCode, "```\nco‸de\n```", nil),
    ]

    @Test(arguments: unavailableCases)
    func unavailable(_ testCase: Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    @Test(arguments: [FormatCommand.bold, .italic, .strikethrough, .inlineCode, .link])
    func aSelectionOverTheCapIsUnavailable(_ command: FormatCommand) {
        let body = String(repeating: "a", count: LocalInlineStructure.maxSliceBytes + 10)
        let outcome = Formatting.apply(command, selection: NSRange(location: 0, length: body.utf16.count), body: body)
        #expect(outcome == .unavailable)
    }

    struct RepeatCase: Sendable, CustomTestStringConvertible {
        let command: FormatCommand
        let marked: String

        var testDescription: String { "\(command) on \(marked.debugDescription)" }
    }

    static let repeatCases: [RepeatCase] = [FormatCommand.bold, .italic, .strikethrough, .inlineCode].flatMap {
        command in
        ["a «b» c", "«a\nb»", "a‸", "- «x»"].map { RepeatCase(command: command, marked: $0) }
    }

    @Test(arguments: repeatCases)
    func repeatingRestoresTheText(_ testCase: RepeatCase) throws {
        let (body, selection) = FormattingBlockTests.parse(testCase.marked)
        guard case .edit(let first) = Formatting.apply(testCase.command, selection: selection, body: body) else {
            Issue.record("first application unavailable")
            return
        }
        let once = Self.applied(first, to: body)
        guard case .edit(let second) = Formatting.apply(testCase.command, selection: first.selection, body: once) else {
            Issue.record("second application unavailable")
            return
        }
        expectSameBytes(Self.applied(second, to: once), body)
    }

    @Test
    func repeatingOnFormattedTextRemovesThenAddsAgain() throws {
        let (body, selection) = FormattingBlockTests.parse("**a «b» c**")
        guard case .edit(let first) = Formatting.apply(.bold, selection: selection, body: body) else {
            Issue.record("first application unavailable")
            return
        }
        let once = Self.applied(first, to: body)
        guard case .edit(let second) = Formatting.apply(.bold, selection: first.selection, body: once) else {
            Issue.record("second application unavailable")
            return
        }
        expectSameBytes(once, "a b c")
        expectSameBytes(Self.applied(second, to: once), "a **b** c")
    }

    @Test
    func editsAreAscendingAndDoNotOverlap() {
        for (command, marked) in [
            (FormatCommand.bold, "«a **b»** c"), (.bold, "«a **b** c»"), (.italic, "«*a* b *c*»"),
            (.bold, "a *b «c* d»"), (.inlineCode, "«a`b\n`c»"),
        ] {
            let (body, selection) = FormattingBlockTests.parse(marked)
            guard case .edit(let result) = Formatting.apply(command, selection: selection, body: body) else {
                Issue.record("unavailable for \(marked)")
                continue
            }
            var end = 0
            for edit in result.edits {
                #expect(edit.range.location >= end)
                end = NSMaxRange(edit.range)
            }
        }
    }

    private static func applied(_ result: EditResult, to body: String) -> String {
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return text as String
    }
}
