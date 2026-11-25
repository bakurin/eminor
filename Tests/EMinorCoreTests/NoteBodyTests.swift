import EMinorCore
import EMinorTestSupport
import Testing

struct NoteBodyTests {
    @Test func anEmptyBodyBecomesTheHeadingAlone() {
        expectSameBytes(NoteBody.withTitle("Plan", body: ""), "# Plan\n")
    }

    @Test(arguments: [
        "text",
        "text\n",
        "#x",
        "####### x",
        "   # x",
        "\t# x",
        "text\n# x\n",
    ])
    func aBodyWithoutALeadingHeadingGetsTheTitleAndABlankLine(body: String) {
        expectSameBytes(NoteBody.withTitle("Plan", body: body), "# Plan\n\n" + body)
    }

    @Test(arguments: [
        "# x",
        "# x\nmore\n",
        "###### x",
        "#",
        "###",
        "#\tx",
        "## ",
        "\n\n# x\n",
        "  \n\t\n# x",
        "# x\r\nmore\r\n",
        "\r\n#\r\n",
    ])
    func aBodyStartingWithAHeadingIsUnchanged(body: String) {
        expectSameBytes(NoteBody.withTitle("Plan", body: body), body)
    }

    @Test func aCRLFBodyWithoutAHeadingKeepsItsBytesAfterTheTitle() {
        expectSameBytes(NoteBody.withTitle("Plan", body: "one\r\ntwo\r\n"), "# Plan\n\none\r\ntwo\r\n")
    }

    @Test func aBlankBodyIsNotEmptyAndIsKept() {
        expectSameBytes(NoteBody.withTitle("Plan", body: "\n"), "# Plan\n\n\n")
    }

    @Test func theTitleIsWrittenAsGiven() {
        expectSameBytes(NoteBody.withTitle("caf\u{E9} #1", body: ""), "# caf\u{E9} #1\n")
    }
}
