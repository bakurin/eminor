import Foundation
import Testing

@testable import EMinorCore

struct MarkdownDocumentParserTests {
    @Test(arguments: [
        ("a\u{0}b", "a b"),
        ("a\rb", "a b"),
        ("a\r", "a "),
        ("a\r\nb", "a\r\nb"),
        ("a\n\rb", "a\n b"),
    ])
    func parseableBytesReplaceNulAndLoneCarriageReturnKeepingLength(_ input: String, _ expected: String) {
        let bytes = Array(input.utf8)
        let result = MarkdownDocumentParser.parseableBytes(bytes)
        #expect(result.count == bytes.count)
        #expect(result == Array(expected.utf8))
    }

    @Test func sourceHoldsTheOriginalBytesAndLengths() {
        let text = "a\u{0}é\r\n😀"
        let source = MarkdownDocumentParser.source(of: text)
        #expect(source.bytes == Array(text.utf8))
        #expect(source.utf16Length == text.utf16.count)
        #expect(source.offsets.lineCount == 2)
    }

    @Test func sourceOfEmptyTextIsEmpty() {
        let source = MarkdownDocumentParser.source(of: "")
        #expect(source.bytes.isEmpty)
        #expect(source.utf16Length == 0)
    }

    @Test func sourceOfBridgedTextMatchesNativeText() {
        let native = "one\ntwo é\n😀 three"
        let bridged = NSMutableString(string: native) as String
        let fromBridged = MarkdownDocumentParser.source(of: bridged)
        let fromNative = MarkdownDocumentParser.source(of: native)
        #expect(fromBridged.bytes == fromNative.bytes)
        #expect(fromBridged.utf16Length == fromNative.utf16Length)
        #expect(fromBridged.offsets.lineCount == fromNative.offsets.lineCount)
    }

    @Test func documentIsParsedFromTheRewrittenBytes() {
        let source = MarkdownDocumentParser.source(of: "# Title\rbody")
        let childCount = MarkdownDocumentParser.withDocument(source) { $0.childCount }
        #expect(childCount == 1)
    }

    @Test func bodyAtTheDepthLimitRunsWork() {
        let body = String(repeating: "> ", count: MarkdownDocumentParser.maxContainerDepth) + "x"
        let source = MarkdownDocumentParser.source(of: body)
        #expect(MarkdownDocumentParser.withDocument(source) { _ in true } != nil)
    }

    @Test func bodyOverTheDepthLimitReturnsNilWithoutRunningWork() {
        let body = String(repeating: "> ", count: MarkdownDocumentParser.maxContainerDepth + 1) + "x"
        let source = MarkdownDocumentParser.source(of: body)
        let result = MarkdownDocumentParser.withDocument(source) { _ in true }
        #expect(result == nil)
    }
}
