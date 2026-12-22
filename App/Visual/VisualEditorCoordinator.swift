import AppKit
import EMinorAppCore
import EMinorCore

// Owns what Visual knows about the shown note: the model that follows the text storage, the display delegate and
// the redraws. The model follows the text in both modes so a switch needs no parse
@MainActor
final class VisualEditorCoordinator: NSObject {
    struct GridHit {
        // The offset of the table's first character, where its grid is drawn
        let offset: Int
        let cell: PreviewTableView.CellHit
    }

    private struct Announcement {
        let range: NSRange
        let replacementLength: Int

        var changeInLength: Int { replacementLength - range.length }
    }

    private(set) var model = VisualModel()
    private(set) var isVisual = false
    // What the display shows as source: the elements the cursor reveals
    private(set) var revealed: Set<VisualID> = []
    var isComposing: () -> Bool = { false }
    // Fonts and sizes the display measures with; a change drops the symbols and grids, which carry their size
    var theme = EditorTheme(
        textFont: UserSettings.defaultTextFont,
        codeFont: UserSettings.defaultCodeFont,
        size: UserSettings.defaultFontSize
    ) {
        didSet {
            symbols.removeAll()
            gridCache.removeAll()
        }
    }
    // Runs once per generation after the storage finished processing an edit
    var followUp: (@MainActor () -> Void)?

    private let textView: NSTextView
    private let contentStorage: NSTextContentStorage
    private let storage: NSTextStorage
    private let contentDelegate = VisualContentStorageDelegate()
    private let layoutDelegate = VisualLayoutManagerDelegate()
    private let gridCache = VisualGridCache()
    private var symbols: [VisualSymbolAttachment.Kind: VisualSymbolAttachment] = [:]
    private var announcements: [Announcement] = []
    private var isReplacing = false
    private var isFollowUpPending = false
    private var isCaretRefreshPending = false
    private var reveal = RevealState()
    private(set) lazy var accessibility = VisualAccessibility(coordinator: self, textView: textView)
    private lazy var scrollKeeper = VisualScrollKeeper(textView: textView)
    // The grid row of the last click on a grid, for the reveal that click causes
    private var clickedGridRow: VisualScrollKeeper.GridRow?
    #if DEBUG
        let editCheck = StorageEditCheck()
    #endif

    var generation: Int { model.generation }
    // Whether an edit was processed whose follow-up has not run yet; the selection moves with it
    var hasPendingEdit: Bool { isFollowUpPending }

    init?(textView: NSTextView) {
        guard let contentStorage = textView.textContentStorage, let storage = contentStorage.textStorage else {
            return nil
        }
        self.textView = textView
        self.contentStorage = contentStorage
        self.storage = storage
        super.init()
        contentDelegate.coordinator = self
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(storageDidProcessEditing),
            name: NSTextStorage.didProcessEditingNotification,
            object: storage
        )
    }

    // MARK: Mode

    func setVisual(_ isVisual: Bool, redraws: Bool = true) {
        guard isVisual != self.isVisual else {
            return
        }
        self.isVisual = isVisual
        contentStorage.delegate = isVisual ? contentDelegate : nil
        textView.textLayoutManager?.delegate = isVisual ? layoutDelegate : nil
        if redraws {
            redrawEverything()
        }
    }

    // MARK: Model

    // Takes a finished parse. Returns whether the model accepted it, and the redraw it needs in Visual
    func accept(_ styling: MarkdownStyling, generation parseGeneration: Int) -> Bool {
        let previous = model
        let previousRevealed = revealed
        guard model.accept(styling, generation: parseGeneration) else {
            return false
        }
        landed(previous: previous, previousRevealed: previousRevealed)
        return true
    }

    // Replaces the whole text as a declared replacement: the model is installed for the generation the replacement
    // reaches, so the first layout already has it
    func replaceText(with text: String, styling: MarkdownStyling) {
        let target = model.generation + 1
        gridCache.removeAll()
        model.install(styling, forGeneration: target)
        model.beginReplacement()
        isReplacing = true
        textView.string = text
        isReplacing = false
        model.endReplacement()
        if model.generation < target {
            model.install(styling, forGeneration: model.generation)
        }
        refreshRevealed()
    }

    // Takes the styling of the text as it is now, which replaces the parse and the edits logged since
    func install(_ styling: MarkdownStyling) {
        let previous = model
        let previousRevealed = revealed
        model.install(styling, forGeneration: model.generation)
        landed(previous: previous, previousRevealed: previousRevealed)
    }

    // MARK: Reveal

    // Feeds the reveal rules and redraws what they change. A note that is shown or reloaded replaces the text, which
    // is drawn on its own, so those events do not redraw
    func handle(_ event: RevealState.Event) {
        let previousRevealed = revealed
        let gridRow = clickedGridRow
        clickedGridRow = nil
        guard let change = reveal.handle(event, in: model) else {
            return
        }
        refreshRevealed()
        switch event {
        case .noteShown, .noteReloaded:
            scrollKeeper?.reset()
            return
        default:
            break
        }
        let measurement = measureScroll(for: change, gridRow: gridRow)
        redrawIfVisual(previous: model, previousRevealed: previousRevealed)
        if let measurement {
            scrollKeeper?.correct(measurement)
        }
    }

    func symbol(for symbol: VisualSymbol) -> VisualSymbolAttachment? {
        guard let kind = VisualSymbolAttachment.Kind(symbol) else {
            return nil
        }
        if let cached = symbols[kind] {
            return cached
        }
        let made = VisualSymbolAttachment.make(kind, theme: theme)
        symbols[kind] = made
        return made
    }

    // The attachment that draws the grid of a table, which the delegate puts at the table's first character
    func gridAttachment(for identity: VisualID) -> VisualTableAttachment? {
        guard let table = model.table(for: identity) else {
            return nil
        }
        let theme = theme
        return VisualTableAttachment(identity: identity, content: table.content, cache: gridCache) { [textView] in
            // The text view handles every click on a grid, so the grid never reports a link itself
            let content = PreviewTheme(editorTheme: theme).tableContent(for: table.content, onLink: { _ in })
            let grid = PreviewTableView(content: content, isMouseTransparent: true)
            grid.setAccessibilityParent(textView)
            return grid
        }
    }

    // The grid under a point of the text view and the cell nearest to it; nil when the point is not over a grid
    func gridHit(at point: NSPoint) -> GridHit? {
        guard isVisual, model.length == storage.length, let layout = textView.textLayoutManager else {
            return nil
        }
        let origin = textView.textContainerOrigin
        let layoutPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layout.textLayoutFragment(for: layoutPoint),
            fragment.layoutFragmentFrame.contains(layoutPoint)
        else {
            return nil
        }
        let offset = contentStorage.offset(
            from: contentStorage.documentRange.location,
            to: fragment.rangeInElement.location
        )
        guard case .replaced(.grid) = model.state(at: offset, revealed: revealed),
            let grid = gridCache.displayedGrid(at: point, in: textView),
            let cell = grid.cellHit(at: grid.convert(point, from: textView))
        else {
            return nil
        }
        return GridHit(offset: offset, cell: cell)
    }

    // The source offset a click on the grid puts the cursor at: the clicked character of the cell's source. `nil`
    // when an edit since the parse may have moved the table
    func sourceOffset(of hit: GridHit) -> Int? {
        clickedGridRow = VisualScrollKeeper.GridRow(tableOffset: hit.offset, top: hit.cell.rowTop)
        return EditorClick.gridSourceOffset(
            hitting: hit.offset,
            in: model,
            cell: (hit.cell.row, hit.cell.column),
            displayedOffset: hit.cell.displayedOffset,
            body: storage.string,
            revealed: revealed
        )
    }

    func displayedGrids() -> [PreviewTableView] {
        gridCache.displayedGrids()
    }

    func appearanceDidChange() {
        gridCache.appearanceDidChange()
    }

    // Whether the paragraph starting at an offset is not part of the layout
    func isLeftOut(at offset: Int) -> Bool {
        guard isVisual, model.length == storage.length else {
            return false
        }
        return model.state(at: offset, revealed: revealed) == .leftOut
    }

    // The checkbox whose symbol covers the character at an offset
    func checkbox(hitting offset: Int) -> TaskCheckbox? {
        guard isVisual else {
            return nil
        }
        return EditorClick.checkbox(hitting: offset, in: model, revealed: revealed)
    }

    func link(at offset: Int) -> LinkSpan? {
        guard isVisual else {
            return nil
        }
        return model.links(in: NSRange(location: offset, length: 1)).first { NSLocationInRange(offset, $0.range) }
    }

    func cursor(for text: NSString) -> VisualCursor {
        VisualCursor(model: model, text: text, revealed: revealed)
    }

    // MARK: Edits

    func announceEdit(range: NSRange, replacement: String) {
        let announcement = Announcement(range: range, replacementLength: (replacement as NSString).length)
        announcements.append(announcement)
        #if DEBUG
            editCheck.announce(range: range, replacementLength: announcement.replacementLength)
        #endif
    }

    // The edit hook runs when the storage finishes an edit, so it only records; the follow-up runs after the edit
    // is complete, from `textDidChange` when the text view calls it and otherwise from a hop
    func performFollowUp() {
        guard isFollowUpPending else {
            return
        }
        isFollowUpPending = false
        announcements.removeAll()
        #if DEBUG
            editCheck.clearAnnouncements()
        #endif
        followUp?()
    }

    // MARK: Redraw

    private func redrawEverything() {
        guard storage.length > 0 else {
            return
        }
        contentStorage.performEditingTransaction {
            storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
        }
    }

    // Notifies an attribute-only change over the first character of every paragraph the ranges touch, which makes
    // the layout ask for those paragraphs again without touching the text, the undo history or the delegate
    // A paragraph whose grid draws what it drew before is left out of the redraw: a table added or removed above
    // renumbers the tables below it, and rebuilding every one of their grids would cost far more than it shows
    func redraw(_ ranges: [NSRange], unlessSameGridAs previous: (model: VisualModel, revealed: Set<VisualID>)? = nil) {
        guard !ranges.isEmpty, storage.length > 0 else {
            return
        }
        defer { refreshCaret() }
        let text = storage.string as NSString
        contentStorage.performEditingTransaction {
            var lastParagraphStart = -1
            for range in ranges {
                var position = min(range.location, text.length - 1)
                let end = min(NSMaxRange(range), text.length)
                while position < end {
                    let paragraph = text.paragraphRange(for: NSRange(location: position, length: 0))
                    let isUnchangedGrid =
                        previous.map {
                            model.drawsSameGrid(
                                as: $0.model,
                                at: paragraph.location,
                                previousRevealed: $0.revealed,
                                revealed: revealed
                            )
                        } ?? false
                    if paragraph.location != lastParagraphStart, !isUnchangedGrid {
                        storage.edited(
                            .editedAttributes,
                            range: NSRange(location: paragraph.location, length: 1),
                            changeInLength: 0
                        )
                        lastParagraphStart = paragraph.location
                    }
                    position = max(NSMaxRange(paragraph), position + 1)
                }
            }
        }
    }

    // The insertion point is drawn from the layout it was last placed in, so it is placed again once the layout
    // that an attribute-only change invalidated has settled
    func refreshCaret() {
        guard !isCaretRefreshPending else {
            return
        }
        isCaretRefreshPending = true
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            isCaretRefreshPending = false
            ensureLayoutAroundCaret()
            textView.updateInsertionPointStateAndRestartTimer(true)
        }
    }

    // A redraw leaves the paragraphs it touched without layout until the next display pass, and an insertion point
    // placed before then finds no line for its rectangle and stays hidden until the next key
    private func ensureLayoutAroundCaret() {
        guard let layout = textView.textLayoutManager else {
            return
        }
        let text = storage.string as NSString
        let caret = min(textView.selectedRange().location, text.length)
        let before = text.paragraphRange(for: NSRange(location: max(caret - 1, 0), length: caret > 0 ? 1 : 0))
        let around = NSUnionRange(before, text.paragraphRange(for: NSRange(location: caret, length: 0)))
        let documentStart = contentStorage.documentRange.location
        guard let start = contentStorage.location(documentStart, offsetBy: around.location),
            let end = contentStorage.location(start, offsetBy: around.length),
            let range = NSTextRange(location: start, end: end)
        else {
            return
        }
        layout.ensureLayout(for: range)
    }

    // MARK: Private helpers

    private func landed(previous: VisualModel, previousRevealed: Set<VisualID>) {
        _ = reveal.handle(.markupLanded(previous: previous), in: model)
        refreshRevealed()
        redrawIfVisual(previous: previous, previousRevealed: previousRevealed)
    }

    private func redrawIfVisual(previous: VisualModel, previousRevealed: Set<VisualID>) {
        if isVisual {
            redraw(
                model.redrawRanges(from: previous, previousRevealed: previousRevealed, revealed: revealed),
                unlessSameGridAs: (previous, previousRevealed)
            )
        }
    }

    // A change that comes from an edit, or that the layout cannot answer for yet, never scrolls
    private func measureScroll(for change: RevealState.Change, gridRow: VisualScrollKeeper.GridRow?)
        -> VisualScrollKeeper.Measurement?
    {
        let cause = ScrollCorrection.Cause(change.cause)
        guard isVisual, cause != .edit, !isFollowUpPending, !isReplacing, model.isCurrent,
            model.length == storage.length
        else {
            return nil
        }
        let blocks = change.openedBlocks.union(change.closedBlocks).compactMap { model.blockRange(of: $0) }
            .sorted { $0.location < $1.location }
        return scrollKeeper?.measure(
            cause: cause,
            blocks: blocks,
            selection: textView.selectedRange(),
            gridRow: gridRow
        )
    }

    private func refreshRevealed() {
        let previous = revealed
        revealed = reveal.revealed
        if isVisual, AccessibleText.readsDifferently(revealedBefore: previous, revealedAfter: revealed) {
            NSAccessibility.post(element: textView, notification: .valueChanged)
        }
    }

    @objc private func storageDidProcessEditing(_ notification: Notification) {
        guard storage.editedMask.contains(.editedCharacters) else {
            return
        }
        let changeInLength = storage.changeInLength
        let edited = announcedRange(forChange: changeInLength) ?? storage.editedRange
        model.textDidChange(editedRange: edited, changeInLength: changeInLength, newLength: storage.length)
        #if DEBUG
            let undoManager = textView.undoManager
            editCheck.processed(
                editedRange: edited,
                changeInLength: changeInLength,
                isExpectedWithoutAnnouncement: isReplacing || undoManager?.isUndoing == true
                    || undoManager?.isRedoing == true || textView.hasMarkedText(),
                modelGeneration: model.generation
            )
        #endif
        if !isReplacing {
            scheduleFollowUp()
        }
    }

    // The storage widens its edited range to whole paragraphs when it fixes attributes, so the exact range comes
    // from the announcement when there is one
    private func announcedRange(forChange changeInLength: Int) -> NSRange? {
        guard
            let index = announcements.firstIndex(where: {
                $0.changeInLength == changeInLength
                    && NSMaxRange(NSRange(location: $0.range.location, length: $0.replacementLength)) <= storage.length
            })
        else {
            return nil
        }
        let announcement = announcements[index]
        announcements.removeSubrange(...index)
        return NSRange(location: announcement.range.location, length: announcement.replacementLength)
    }

    private func scheduleFollowUp() {
        guard !isFollowUpPending else {
            return
        }
        isFollowUpPending = true
        Task { @MainActor [weak self] in
            self?.performFollowUp()
        }
    }
}
