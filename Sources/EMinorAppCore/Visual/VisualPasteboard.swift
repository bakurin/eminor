#if os(macOS)
    import EMinorCore
    import Foundation

    /// What copy, cut, Copy as Markdown and paste put on and take from the pasteboard, as values. The pasteboard
    /// itself belongs to the app.
    public enum VisualPasteboard {
        /// What `⌘C` and `⌘X` put on the pasteboard.
        public struct Copy: Equatable, Sendable {
            /// The plain text other apps receive.
            public let plainText: String
            /// The markdown that goes under the private type and that the rich text for other apps is rendered
            /// from, or `nil` in Markdown, where only the source is copied.
            public let markdown: String?
        }

        /// What a paste finds on the pasteboard.
        public struct Contents: Equatable, Sendable {
            /// The plain text on the pasteboard.
            public let plainText: String?
            /// The markdown under the private type, which only E Minor writes.
            public let markdown: String?

            /// What a paste finds: either type can be missing.
            public init(plainText: String? = nil, markdown: String? = nil) {
                self.plainText = plainText
                self.markdown = markdown
            }
        }

        /// What `⌘C` and `⌘X` put on the pasteboard for `selection`, or `nil` when nothing is selected and the
        /// command does nothing.
        ///
        /// `markup` is the markup of `body`, as `VisualModel.markupMatchingText(for:)` gives it, and is read only
        /// in Visual. A cut removes the selection afterwards, which the caller does.
        public static func copy(
            selection: NSRange,
            body: String,
            mode: NoteOpenMode,
            markup: VisualMarkup
        ) -> Copy? {
            guard selection.length > 0 else {
                return nil
            }
            let markdownText = markdown(selection: selection, body: body, mode: mode, markup: markup)
            switch mode {
            case .markdown:
                return Copy(plainText: markdownText, markdown: nil)
            case .visual:
                return Copy(
                    plainText: VisualText.renderedText(of: selection, body: body, markup: markup),
                    markdown: markdownText
                )
            }
        }

        /// What Copy as Markdown (`⇧⌘C`) puts on the pasteboard: the markdown of the selection, or of the whole
        /// body when nothing is selected.
        public static func markdown(
            selection: NSRange,
            body: String,
            mode: NoteOpenMode,
            markup: VisualMarkup
        ) -> String {
            guard selection.length > 0 else {
                return body
            }
            switch mode {
            case .markdown:
                return UTF16Text.substring(of: body, in: selection)
            case .visual:
                return VisualText.completeMarkdown(of: selection, body: body, markup: markup)
            }
        }

        /// The text a paste inserts, or `nil` when the pasteboard holds none.
        ///
        /// The private markdown comes first, so formatting survives moving text within and between notes; inside
        /// code the plain text is inserted, which is the rendered text. Text from other apps is plain, markers
        /// and all. The insertion is an ordinary replacement of the selection.
        public static func paste(_ contents: Contents, isInsideCode: Bool) -> String? {
            if isInsideCode {
                return contents.plainText ?? contents.markdown
            }
            return contents.markdown ?? contents.plainText
        }

        /// Whether an offset is inside code: on a line of a fenced block or between the backticks of inline code.
        public static func isInsideCode(at offset: Int, in markup: VisualMarkup) -> Bool {
            let inBlock = markup.blocks.contains { block in
                guard case .code = block.kind, let first = block.lineRanges.first, let last = block.lineRanges.last
                else {
                    return false
                }
                let end = NSMaxRange(last)
                return offset > first.location && (offset < end || (offset == end && block.isLastInNote))
            }
            guard !inBlock else {
                return true
            }
            return markup.elements.contains { element in
                element.kind == .inlineCode && offset >= element.contentRange.location
                    && offset <= NSMaxRange(element.contentRange)
            }
        }
    }
#endif
