import AppKit
import EMinorAppCore
import EMinorCore

// Prints a PreviewDocument to a PDF file by laying out the Preview views offscreen
@MainActor
enum NotePDFExporter {
    // Returns `false` when the print operation fails
    static func printPDF(_ document: PreviewDocument, theme: PreviewTheme, to temporaryURL: URL) -> Bool {
        guard let light = NSAppearance(named: .aqua),
            let printInfo = makePrintInfo(saving: temporaryURL)
        else {
            return false
        }
        let pageWidth = printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin
        let pageHeight = printInfo.paperSize.height - printInfo.topMargin - printInfo.bottomMargin
        guard pageWidth > 0, pageHeight > 0,
            let textView = layOut(
                document,
                theme: theme,
                appearance: light,
                pageWidth: pageWidth,
                pageHeight: pageHeight
            )
        else {
            return false
        }
        let pages = PrintPagination.pageRanges(
            breaks: pageBreaks(in: textView, pageHeight: pageHeight),
            contentHeight: textView.frame.height,
            pageHeight: pageHeight
        )
        guard !pages.isEmpty else {
            return false
        }

        let operation = NSPrintOperation(
            view: PaginatedPrintView(content: textView, pages: pages),
            printInfo: printInfo
        )
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        var isPrinted = false
        light.performAsCurrentDrawingAppearance {
            isPrinted = operation.run()
        }
        return isPrinted
    }

    private static func makePrintInfo(saving url: URL) -> NSPrintInfo? {
        guard let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo else {
            return nil
        }
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        return printInfo
    }

    private static func layOut(
        _ document: PreviewDocument,
        theme: PreviewTheme,
        appearance: NSAppearance,
        pageWidth: CGFloat,
        pageHeight: CGFloat
    ) -> PreviewTextView? {
        var exportTheme = theme
        exportTheme.tintsSymbols = true
        let textView = PreviewTextView.make(theme: exportTheme)
        textView.appearance = appearance
        textView.textContainerInset = .zero
        textView.frame = NSRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        textView.show(document, generation: 0)
        guard let layoutManager = textView.textLayoutManager else {
            return nil
        }
        layoutManager.ensureLayout(for: layoutManager.documentRange)
        textView.sizeToFit()
        textView.layoutSubtreeIfNeeded()
        return textView
    }

    // A fragment taller than a page also breaks between its lines, so a long code block fills pages instead of
    // leaving a gap before it
    private static func pageBreaks(in textView: PreviewTextView, pageHeight: CGFloat) -> [CGFloat] {
        var breaks: [CGFloat] = []
        textView.textLayoutManager?.enumerateTextLayoutFragments(
            from: textView.textLayoutManager?.documentRange.location,
            options: [.ensuresLayout]
        ) { fragment in
            let frame = fragment.layoutFragmentFrame
            breaks.append(frame.maxY)
            if frame.height > pageHeight {
                breaks.append(contentsOf: fragment.textLineFragments.map { frame.minY + $0.typographicBounds.maxY })
            }
            return true
        }
        for table in tableViews(in: textView) {
            breaks.append(contentsOf: table.rowBottoms.map { textView.convert(CGPoint(x: 0, y: $0), from: table).y })
        }
        return breaks
    }

    private static func tableViews(in view: NSView) -> [PreviewTableView] {
        view.subviews.flatMap { subview in
            (subview as? PreviewTableView).map { [$0] } ?? tableViews(in: subview)
        }
    }
}
