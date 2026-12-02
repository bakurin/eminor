import Foundation
import Markdown

/// Turns a note body into a `PreviewDocument`.
public struct PreviewRenderer: Sendable {
    public init() {}

    /// Renders a note body; the result depends only on `body`.
    ///
    /// Footnotes, wiki links and bare URLs stay plain text, as in the editor. A body with a line that opens more than
    /// 20,000 block containers, or one whose parsing thread cannot be created, is returned as one paragraph of its
    /// source text.
    public func render(_ body: String) -> PreviewDocument {
        let source = MarkdownDocumentParser.source(of: body)
        let rendered = MarkdownDocumentParser.withDocument(source) { document in
            var collector = Collector(bytes: source.bytes, offsets: source.offsets)
            collector.visit(document)
            return collector.document()
        }
        return rendered ?? plain(body, source: source)
    }

    private func plain(_ body: String, source: MarkdownDocumentParser.Source) -> PreviewDocument {
        let whole = NSRange(location: 0, length: source.utf16Length)
        return PreviewDocument(
            text: body,
            runs: StyleRuns.flatten(spans: [], length: source.utf16Length),
            blocks: [PreviewBlock(kind: .paragraph, displayRange: whole, sourceRange: whole)]
        )
    }
}
