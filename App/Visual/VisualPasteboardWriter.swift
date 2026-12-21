import AppKit
import EMinorAppCore
import EMinorCore

// What the editor puts on and reads from the pasteboard in Visual; what to put there is decided by
// `VisualPasteboard`
@MainActor
enum VisualPasteboardWriter {
    static let markdownType = NSPasteboard.PasteboardType("app.eminor.markdown")

    static func write(
        _ copy: VisualPasteboard.Copy,
        to pasteboard: NSPasteboard,
        wanting types: [NSPasteboard.PasteboardType],
        theme: EditorTheme
    ) -> Bool {
        let missing = types.filter { !(pasteboard.types ?? []).contains($0) }
        let immediate = missing.filter { $0 != .rtf }
        if !immediate.isEmpty {
            pasteboard.addTypes(immediate, owner: nil)
        }
        var isWritten = false
        if types.contains(.string) {
            isWritten = pasteboard.setString(copy.plainText, forType: .string) || isWritten
        }
        guard let markdown = copy.markdown else {
            return isWritten
        }
        // Rendering the whole selection is costly, so the destination triggers it only when it asks for rich text
        if missing.contains(.rtf) {
            pasteboard.addTypes([.rtf], owner: RichTextProvider(markdown: markdown, theme: theme))
            isWritten = true
        }
        if types.contains(markdownType) {
            isWritten = pasteboard.setString(markdown, forType: markdownType) || isWritten
        }
        return isWritten
    }

    // Copy as Markdown: other apps receive the markdown as plain text and nothing else
    @discardableResult
    static func writeMarkdownOnly(_ markdown: String, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(markdown, forType: .string)
    }

    static func contents(of pasteboard: NSPasteboard) -> VisualPasteboard.Contents {
        VisualPasteboard.Contents(
            plainText: pasteboard.string(forType: .string),
            markdown: pasteboard.string(forType: markdownType)
        )
    }

    @MainActor
    private final class RichTextProvider: NSObject, NSPasteboardTypeOwner {
        private let markdown: String
        private let theme: EditorTheme

        init(markdown: String, theme: EditorTheme) {
            self.markdown = markdown
            self.theme = theme
        }

        // The pasteboard asks for promised data on the main thread
        nonisolated func pasteboard(_ pasteboard: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
            // Not Sendable, and used only inside this main-thread call
            nonisolated(unsafe) let board = pasteboard
            MainActor.assumeIsolated {
                guard type == .rtf, let data = VisualPasteboardWriter.richText(forMarkdown: markdown, theme: theme)
                else {
                    return
                }
                board.setData(data, forType: .rtf)
            }
        }
    }

    static func richText(forMarkdown markdown: String, theme: EditorTheme) -> Data? {
        let document = PreviewRenderer().render(markdown)
        let attributed = NSMutableAttributedString(
            attributedString: PreviewTheme(editorTheme: theme).attributedString(for: document, onLink: { _ in })
        )
        // RTF carries no drawn symbols or grids; their placeholder characters would paste as stray marks
        var attachmentRanges: [NSRange] = []
        attributed.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: attributed.length),
            options: []
        ) { value, range, _ in
            if value != nil {
                attachmentRanges.append(range)
            }
        }
        for range in attachmentRanges.reversed() {
            attributed.deleteCharacters(in: range)
        }
        // Dynamic colours resolve to the current appearance; light keeps text readable in documents
        var data: Data?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            data = try? attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
        }
        return data
    }
}
