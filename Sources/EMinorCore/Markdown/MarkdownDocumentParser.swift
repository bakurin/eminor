import Foundation
import Markdown

// Turns a note body into a `swift-markdown` document without risking the caller's stack or the parser's columns
enum MarkdownDocumentParser {
    // A body copied once into contiguous UTF-8, with the offsets over it
    struct Source: Sendable {
        let bytes: [UInt8]
        let offsets: TextOffsets
        let utf16Length: Int
    }

    static func source(of text: String) -> Source {
        var contiguous = text
        contiguous.makeContiguousUTF8()
        return Source(
            bytes: Array(contiguous.utf8),
            offsets: TextOffsets(contiguous),
            utf16Length: contiguous.utf16.count
        )
    }

    // Returns nil, without running `work`, when a line opens more than `maxContainerDepth` containers or the thread
    // cannot be created. Document columns index `source.bytes`. With `readsLoneDashAsText` a lone `-` under text is
    // paragraph text, not a setext underline (D80)
    static func withDocument<Output: Sendable>(
        _ source: Source,
        readsLoneDashAsText: Bool = false,
        _ work: @escaping @Sendable (Document) -> Output
    ) -> Output? {
        let parseable = parseableBytes(source.bytes)
        if exceedsContainerDepth(parseable) {
            return nil
        }
        let offsets = source.offsets
        return LargeStack.run {
            work(readsLoneDashAsText ? documentReadingLoneDashAsText(parseable, offsets: offsets) : parse(parseable))
        }
    }

    static func parse(_ bytes: [UInt8]) -> Document {
        Document(parsing: String(decoding: bytes, as: UTF8.self), options: [.disableSmartOpts])
    }

    // Every replacement keeps the byte length, so the parser's columns index the original bytes. A lone CR would
    // start a line for the parser but is ordinary content everywhere else, and a NUL would grow to three bytes
    static func parseableBytes(_ bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        for index in result.indices {
            switch result[index] {
            case 0:
                result[index] = UInt8(ascii: " ")
            case UInt8(ascii: "\r") where index + 1 == result.count || result[index + 1] != UInt8(ascii: "\n"):
                result[index] = UInt8(ascii: " ")
            default:
                break
            }
        }
        return result
    }
}
