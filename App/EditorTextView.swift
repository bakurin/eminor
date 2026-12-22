import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorTextView: NSTextView {
    // Returns the styling that matches the current text; called only for a click that could act
    var stylingForClick: (@MainActor () -> MarkdownStyling?)?
    // Returns the styling only when it matches the current text; hovering never restyles
    var stylingForPointer: (@MainActor () -> MarkdownStyling?)?
    var openLink: (@MainActor (LinkSpan) -> Void)?
    // Told of every edit that passes through `shouldChangeText`, before the storage changes
    var willChange: (@MainActor (NSRange, String) -> Void)?
    // Told of a `/` typed with the keyboard, with its offset, once the text holds it
    var didTypeSlash: (@MainActor (Int) -> Void)?
    // Told when undo or redo is about to run
    var undoStepStarting: (@MainActor () -> Void)?
    // Told of what the reveal rules depend on: the mouse, composition and focus
    var revealEvent: (@MainActor (RevealState.Event) -> Void)?
    // Set only for the editor that can show Visual; the key and mouse rules below act while it is shown
    weak var visual: VisualEditorCoordinator?
    // The cause of a selection change made by one of the overrides below, which the delegate cannot tell from the
    // current event
    private(set) var explicitMovement: RevealState.Movement?
    private var pointerTrackingArea: NSTrackingArea?
    private var extensionAnchor: (anchor: Int, head: Int)?
    private var editKind = EditKind.typing
    private var isBackspace = false
    private var isAppEdit = false
    private var isApplyingRule = false
    private var pendingEdit: (selectionBefore: NSRange, kind: EditKind?, changeInLength: Int)?
    private var undoSelectionLog = UndoSelectionLog()
    private var lengthBeforeUndoStep = 0
    private var reportedMarkedRange: NSRange?

    private var visualCoordinator: VisualEditorCoordinator? {
        guard let visual, visual.isVisual, !hasMarkedText() else {
            return nil
        }
        return visual
    }

    // MARK: Layout

    // With line spacing in the paragraph style, a line break inserted in a scrolled note can leave the viewport
    // layout empty: nothing on screen is laid out until the next scroll, and the system hides the insertion point
    // because it finds no line to put it on. Laying the viewport out again lays out the lines on screen
    override func layout() {
        super.layout()
        guard let controller = textLayoutManager?.textViewportLayoutController,
            controller.viewportRange?.isEmpty == true,
            (textContentStorage?.textStorage?.length ?? 0) > 0
        else {
            return
        }
        controller.layoutViewport()
        updateInsertionPointStateAndRestartTimer(true)
    }

    // MARK: Accessibility

    // In Visual assistive apps read the displayed text, so every call that takes or gives a range of it goes through
    // the offset maps; in Markdown the storage is what they read
    private var accessibleIndex: AccessibleTextIndex? {
        visual?.accessibility.index()
    }

    override func accessibilityValue() -> String? {
        accessibleIndex?.value ?? super.accessibilityValue()
    }

    override func accessibilityNumberOfCharacters() -> Int {
        accessibleIndex?.count ?? super.accessibilityNumberOfCharacters()
    }

    override func accessibilitySelectedTextRange() -> NSRange {
        guard let index = accessibleIndex else {
            return super.accessibilitySelectedTextRange()
        }
        return index.valueRange(forStorage: selectedRange())
    }

    override func accessibilitySelectedTextRanges() -> [NSValue]? {
        guard let index = accessibleIndex else {
            return super.accessibilitySelectedTextRanges()
        }
        return selectedRanges.map { NSValue(range: index.valueRange(forStorage: $0.rangeValue)) }
    }

    override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        guard let index = accessibleIndex else {
            super.setAccessibilitySelectedTextRange(range)
            return
        }
        setSelectedRange(index.storageRange(forValue: range))
    }

    override func accessibilitySelectedText() -> String? {
        guard let index = accessibleIndex else {
            return super.accessibilitySelectedText()
        }
        return accessibilityString(for: index.valueRange(forStorage: selectedRange()))
    }

    override func accessibilityString(for range: NSRange) -> String? {
        guard let index = accessibleIndex else {
            return super.accessibilityString(for: range)
        }
        let value = index.value as NSString
        guard range.location >= 0, NSMaxRange(range) <= value.length else {
            return nil
        }
        return value.substring(with: range)
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        guard let index = accessibleIndex, let visual else {
            return super.accessibilityAttributedString(for: range)
        }
        return visual.accessibility.attributedString(for: range, in: index)
    }

    override func accessibilityRange(forLine line: Int) -> NSRange {
        accessibleIndex?.valueRange(ofLine: line) ?? super.accessibilityRange(forLine: line)
    }

    override func accessibilityLine(for index: Int) -> Int {
        accessibleIndex?.line(containingValueOffset: index) ?? super.accessibilityLine(for: index)
    }

    override func accessibilityInsertionPointLineNumber() -> Int {
        guard let index = accessibleIndex else {
            return super.accessibilityInsertionPointLineNumber()
        }
        return index.line(containingValueOffset: index.valueOffset(forStorage: selectedRange().location))
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        guard let index = accessibleIndex else {
            return super.accessibilityFrame(for: range)
        }
        return super.accessibilityFrame(for: index.storageRange(forValue: range))
    }

    override func accessibilityRange(for point: NSPoint) -> NSRange {
        guard let index = accessibleIndex else {
            return super.accessibilityRange(for: point)
        }
        return index.valueRange(forStorage: super.accessibilityRange(for: point))
    }

    override func accessibilityRange(for index: Int) -> NSRange {
        guard let map = accessibleIndex else {
            return super.accessibilityRange(for: index)
        }
        let storageRange = super.accessibilityRange(for: map.storageOffset(forValue: index))
        return map.valueRange(forStorage: storageRange)
    }

    override func accessibilityVisibleCharacterRange() -> NSRange {
        guard let index = accessibleIndex else {
            return super.accessibilityVisibleCharacterRange()
        }
        return index.valueRange(forStorage: super.accessibilityVisibleCharacterRange())
    }

    override func accessibilityChildren() -> [Any]? {
        guard let visual, visual.isVisual else {
            return super.accessibilityChildren()
        }
        let grids = visual.accessibility.grids()
        return grids.isEmpty ? super.accessibilityChildren() : grids
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacementString else {
            return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        }
        if let result = ruleResult(replacing: affectedCharRange, with: replacementString) {
            perform(result)
            return false
        }
        let isAllowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if isAllowed {
            willChange?(affectedCharRange, replacementString)
            if !isApplyingRule {
                pendingEdit = (
                    selectedRange(),
                    isAppEdit ? nil : editKind,
                    (replacementString as NSString).length - affectedCharRange.length
                )
            }
        }
        return isAllowed
    }

    override func didChangeText() {
        super.didChangeText()
        reportMarkedTextIfChanged()
        guard !isApplyingRule, let pendingEdit else {
            return
        }
        self.pendingEdit = nil
        undoSelectionLog.record(
            UndoSelectionLog.Edit(
                kind: pendingEdit.kind,
                selectionBefore: pendingEdit.selectionBefore,
                selectionAfter: selectedRange(),
                changeInLength: pendingEdit.changeInLength
            )
        )
    }

    override func breakUndoCoalescing() {
        super.breakUndoCoalescing()
        undoSelectionLog.breakCoalescing()
    }

    // MARK: Edit kinds

    override func cut(_ sender: Any?) {
        withEditKind(.cut) { super.cut(sender) }
    }

    override func paste(_ sender: Any?) {
        withEditKind(.paste) { super.paste(sender) }
    }

    override func pasteAsPlainText(_ sender: Any?) {
        withEditKind(.paste) { super.pasteAsPlainText(sender) }
    }

    override func pasteAsRichText(_ sender: Any?) {
        withEditKind(.paste) { super.pasteAsRichText(sender) }
    }

    // MARK: Pasteboard

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let types = super.writablePasteboardTypes
        guard visual?.isVisual == true else {
            return types
        }
        return types + [.rtf, VisualPasteboardWriter.markdownType].filter { !types.contains($0) }
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [VisualPasteboardWriter.markdownType] + super.readablePasteboardTypes
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        let types = super.acceptableDragTypes
        return types.contains(VisualPasteboardWriter.markdownType)
            ? types : types + [VisualPasteboardWriter.markdownType]
    }

    override func preferredPasteboardType(
        from availableTypes: [NSPasteboard.PasteboardType],
        restrictedToTypesFrom allowedTypes: [NSPasteboard.PasteboardType]?
    ) -> NSPasteboard.PasteboardType? {
        let isAllowed = allowedTypes?.contains(VisualPasteboardWriter.markdownType) ?? true
        if isAllowed, availableTypes.contains(VisualPasteboardWriter.markdownType) {
            return VisualPasteboardWriter.markdownType
        }
        return super.preferredPasteboardType(from: availableTypes, restrictedToTypesFrom: allowedTypes)
    }

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let visual, visual.isVisual else {
            return super.writeSelection(to: pboard, types: types)
        }
        let selection = selectedRange()
        guard selection.length > 0, let markup = visual.model.markupMatchingText(for: selection) else {
            return super.writeSelection(to: pboard, types: types)
        }
        guard
            let copy = VisualPasteboard.copy(selection: selection, body: string, mode: .visual, markup: markup)
        else {
            return false
        }
        return VisualPasteboardWriter.write(copy, to: pboard, wanting: types, theme: visual.theme)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == VisualPasteboardWriter.markdownType else {
            return readSelectionKeepingKind(from: pboard, type: type)
        }
        let selection = selectedRange()
        var isInsideCode = false
        if let visual, visual.isVisual, let markup = visual.model.markupMatchingText(for: selection) {
            isInsideCode = VisualPasteboard.isInsideCode(at: selection.location, in: markup)
        }
        guard
            let text = VisualPasteboard.paste(VisualPasteboardWriter.contents(of: pboard), isInsideCode: isInsideCode)
        else {
            return false
        }
        var isRead = false
        withEditKind(.paste) {
            if shouldChangeText(in: selection, replacementString: text) {
                replaceCharacters(in: selection, with: text)
                setSelectedRange(NSRange(location: selection.location + (text as NSString).length, length: 0))
                didChangeText()
                isRead = true
            }
        }
        return isRead
    }

    private func readSelectionKeepingKind(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        var isRead = false
        withEditKind(.paste) { isRead = super.readSelection(from: pboard, type: type) }
        return isRead
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        var isPerformed = false
        withEditKind(.paste) { isPerformed = super.performDragOperation(sender) }
        return isPerformed
    }

    // The source of a drag-move is deleted when the drag ends
    override func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        withEditKind(.cut) { super.draggingSession(session, endedAt: screenPoint, operation: operation) }
    }

    override func deleteBackward(_ sender: Any?) {
        withEditKind(.delete, isBackspace: true) { super.deleteBackward(sender) }
    }

    override func deleteForward(_ sender: Any?) {
        withEditKind(.delete) { super.deleteForward(sender) }
    }

    override func deleteWordBackward(_ sender: Any?) {
        withEditKind(.delete) { super.deleteWordBackward(sender) }
    }

    override func deleteWordForward(_ sender: Any?) {
        withEditKind(.delete) { super.deleteWordForward(sender) }
    }

    override func deleteToBeginningOfLine(_ sender: Any?) {
        withEditKind(.delete) { super.deleteToBeginningOfLine(sender) }
    }

    override func deleteToEndOfLine(_ sender: Any?) {
        withEditKind(.delete) { super.deleteToEndOfLine(sender) }
    }

    override func deleteToBeginningOfParagraph(_ sender: Any?) {
        withEditKind(.delete) { super.deleteToBeginningOfParagraph(sender) }
    }

    override func deleteToEndOfParagraph(_ sender: Any?) {
        withEditKind(.delete) { super.deleteToEndOfParagraph(sender) }
    }

    private func withEditKind(_ kind: EditKind, isBackspace backspace: Bool = false, _ body: () -> Void) {
        let saved = (editKind, isBackspace)
        (editKind, isBackspace) = (kind, backspace)
        defer { (editKind, isBackspace) = saved }
        body()
    }

    // MARK: Rules over an edit

    // The rules for hidden markers and for an item's marker replace the ordinary edit with their own, as one undo step
    private func ruleResult(replacing range: NSRange, with replacement: String) -> EditResult? {
        guard !isApplyingRule, let visual else {
            return nil
        }
        let decision = EditRuleGate(mode: editorMode).decision(for: editKind, circumstances: circumstances())
        if decision.appliesItemMarkerBackspace, isBackspace, replacement.isEmpty,
            let result = itemMarkerBackspace(deleting: range)
        {
            return result
        }
        guard decision.appliesPairRules else {
            return nil
        }
        let pairs = visual.model.markerPairs(near: range, revealed: visual.revealed)
        return HiddenMarkerEdit.edits(
            for: TextEdit(range: range, replacement: replacement),
            kind: editKind,
            pairs: pairs
        )
    }

    private func itemMarkerBackspace(deleting range: NSRange) -> EditResult? {
        let caret = selectedRange()
        guard caret.length == 0, caret.location == NSMaxRange(range), mayBeItemText(at: caret.location) else {
            return nil
        }
        return HiddenMarkerEdit.itemMarkerBackspace(at: caret.location, body: string)
    }

    // Reading the fences before the line costs time in proportion to the note, so only a line that starts like an
    // item is handed to the rule
    private func mayBeItemText(at offset: Int) -> Bool {
        let text = string as NSString
        let line = text.lineRange(for: NSRange(location: offset, length: 0))
        var position = line.location
        while position < offset, [0x20, 0x09].contains(text.character(at: position)) {
            position += 1
        }
        guard position < offset, let first = Unicode.Scalar(text.character(at: position)) else {
            return false
        }
        return "-*+0123456789".unicodeScalars.contains(first)
    }

    // A result without edits only places the selection, so it adds nothing to the undo history
    private func perform(_ result: EditResult) {
        defer { scrollRangeToVisible(selectedRange()) }
        guard !result.edits.isEmpty else {
            setSelectedRange(result.selection)
            return
        }
        guard let storage = textContentStorage?.textStorage else {
            return
        }
        let selectionBefore = selectedRange()
        let changeInLength = result.edits.reduce(0) { $0 + (($1.replacement as NSString).length - $1.range.length) }
        isApplyingRule = true
        breakUndoCoalescing()
        undoManager?.beginUndoGrouping()
        let edits = Array(result.edits.reversed())
        for edit in edits where shouldChangeText(in: edit.range, replacementString: edit.replacement) {
            storage.replaceCharacters(in: edit.range, with: edit.replacement)
            didChangeText()
        }
        setSelectedRange(result.selection)
        undoManager?.endUndoGrouping()
        isApplyingRule = false
        undoSelectionLog.record(
            UndoSelectionLog.Edit(
                kind: nil,
                selectionBefore: selectionBefore,
                selectionAfter: selectedRange(),
                changeInLength: changeInLength
            )
        )
        breakUndoCoalescing()
    }

    // MARK: Key rules and formatting commands

    private enum KeyRule {
        case newline
        case lineBreak
        case indent
        case outdent
    }

    // ⇧Return reaches the text view as `insertNewline:` with the modifier only on the event, since the system key
    // bindings map nothing else to `insertLineBreak:` than Control-Return
    override func insertNewline(_ sender: Any?) {
        if isShiftReturnEvent {
            insertLineBreak(sender)
            return
        }
        insertNewlineWithRules(sender)
    }

    // Never `super`: its line separator would put U+2028 in a markdown note
    override func insertLineBreak(_ sender: Any?) {
        if let result = keyRuleResult(.lineBreak) {
            perform(result)
            return
        }
        insertNewlineWithRules(sender)
    }

    var isShiftReturnEvent: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown else {
            return false
        }
        let isReturn = UInt32(event.keyCode) == KeyCodes.returnKey || UInt32(event.keyCode) == KeyCodes.keypadEnter
        return isReturn && event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.shift)
    }

    private func insertNewlineWithRules(_ sender: Any?) {
        if let result = keyRuleResult(.newline) {
            perform(result)
            return
        }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        if let result = keyRuleResult(.indent) {
            perform(result)
            return
        }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if let result = keyRuleResult(.outdent) {
            perform(result)
            return
        }
        super.insertBacktab(sender)
    }

    func perform(_ command: FormatCommand) {
        guard EditRuleGate(mode: editorMode).allowsFormatCommands(circumstances: circumstances()) else {
            return
        }
        switch Formatting.apply(command, selection: selectedRange(), body: nativeBody()) {
        case .edit(let result):
            perform(result)
        case .unavailable:
            NSSound.beep()
        }
    }

    /// Runs a slash item on the `/` and its filter at `trigger`, as one undo step
    func perform(_ command: SlashCommand, trigger: NSRange) {
        guard EditRuleGate(mode: editorMode).allowsFormatCommands(circumstances: circumstances()) else {
            return
        }
        switch command.apply(trigger: trigger, body: nativeBody()) {
        case .edit(let result):
            perform(result)
        case .unavailable:
            NSSound.beep()
        }
    }

    private var editorMode: NoteOpenMode {
        visual?.isVisual == true ? .visual : .markdown
    }

    private func circumstances(pairRulesChangeEdit: Bool = false) -> EditRuleGate.Circumstances {
        EditRuleGate.Circumstances(
            isUndoingOrRedoing: undoManager?.isUndoing == true || undoManager?.isRedoing == true,
            hasMarkedText: hasMarkedText(),
            isAppEdit: isAppEdit,
            pairRulesChangeEdit: pairRulesChangeEdit
        )
    }

    // The text system's string is a bridged UTF-16 string; the core's text work needs native UTF-8 storage
    private func nativeBody() -> String {
        String(decoding: string.utf8, as: UTF8.self)
    }

    private func keyRuleResult(_ rule: KeyRule) -> EditResult? {
        let selection = selectedRange()
        guard !isApplyingRule, visual != nil, KeyRuleFilter.mayHaveKeyRule(in: selection, text: string as NSString)
        else {
            return nil
        }
        var pairRulesChangeEdit = false
        if editorMode == .visual, rule == .newline || rule == .lineBreak {
            pairRulesChangeEdit = pairRulesChangeNewline(replacing: selection)
        }
        let gate = EditRuleGate(mode: editorMode)
        guard
            gate.decision(for: .typing, circumstances: circumstances(pairRulesChangeEdit: pairRulesChangeEdit))
                .appliesKeyRules
        else {
            return nil
        }
        let body = nativeBody()
        switch rule {
        case .newline: return BlockReturn.returnKey(selection: selection, body: body)
        case .lineBreak: return ListKeys.lineBreak(selection: selection, body: body)
        case .indent: return ListKeys.indent(selection: selection, body: body)
        case .outdent: return ListKeys.outdent(selection: selection, body: body)
        }
    }

    private func pairRulesChangeNewline(replacing range: NSRange) -> Bool {
        guard let visual else {
            return false
        }
        let pairs = visual.model.markerPairs(near: range, revealed: visual.revealed)
        return HiddenMarkerEdit.edits(for: TextEdit(range: range, replacement: "\n"), kind: .typing, pairs: pairs)
            != nil
    }

    // MARK: Down out of code

    private func moveOutOfCode() -> Bool {
        let selection = selectedRange()
        guard selection.length == 0, !hasMarkedText(),
            KeyRuleFilter.nextLineIsFence(after: selection.location, text: string as NSString),
            isOnLastRowOfLine(selection.location),
            let target = BlockReturn.lineDown(from: selection.location, body: nativeBody())
        else {
            return false
        }
        extensionAnchor = nil
        var landing = target
        if let visual = visualCoordinator {
            let text = string as NSString
            landing = visual.cursor(for: text).verticalLanding(proposed: target, direction: .forward, column: 0)
        }
        withMovement(.cursorKey) { setSelectedRange(NSRange(location: landing, length: 0)) }
        scrollRangeToVisible(selectedRange())
        return true
    }

    // A long last line wraps into several rows, and ↓ must walk through them before it leaves the block
    private func isOnLastRowOfLine(_ offset: Int) -> Bool {
        let text = string as NSString
        var start = 0
        var end = 0
        var contentsEnd = 0
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: offset, length: 0))
        let caretRow = firstRect(forCharacterRange: NSRange(location: offset, length: 0), actualRange: nil)
        let endRow = firstRect(forCharacterRange: NSRange(location: contentsEnd, length: 0), actualRange: nil)
        return abs(caretRow.midY - endRow.midY) < 1
    }

    // MARK: Selection after undo and redo

    func observeUndoManager(_ manager: UndoManager) {
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(undoStepWillRun),
            name: .NSUndoManagerWillUndoChange,
            object: manager
        )
        center.addObserver(
            self,
            selector: #selector(undoStepWillRun),
            name: .NSUndoManagerWillRedoChange,
            object: manager
        )
        center.addObserver(self, selector: #selector(undoDidRun), name: .NSUndoManagerDidUndoChange, object: manager)
        center.addObserver(self, selector: #selector(redoDidRun), name: .NSUndoManagerDidRedoChange, object: manager)
    }

    // The undo history was cleared with the text, so no group matches the log any more
    func resetUndoSelectionLog() {
        undoSelectionLog.reset()
    }

    @objc private func undoStepWillRun(_ notification: Notification) {
        undoStepStarting?()
        lengthBeforeUndoStep = textContentStorage?.textStorage?.length ?? 0
    }

    @objc private func undoDidRun(_ notification: Notification) {
        restoreSelection(undoSelectionLog.undone(changeInLength: changeSinceUndoStep()))
    }

    @objc private func redoDidRun(_ notification: Notification) {
        restoreSelection(undoSelectionLog.redone(changeInLength: changeSinceUndoStep()))
    }

    private func changeSinceUndoStep() -> Int {
        (textContentStorage?.textStorage?.length ?? 0) - lengthBeforeUndoStep
    }

    private func restoreSelection(_ selection: NSRange?) {
        guard let selection, let length = textContentStorage?.textStorage?.length else {
            return
        }
        let location = min(selection.location, length)
        setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
    }

    // The text view's own mouse handling runs until the button is released, so the release is reported after it
    override func mouseDown(with event: NSEvent) {
        revealEvent?(.mouseDown)
        if let visual, visual.isVisual {
            handleVisualMouseDown(event, in: visual)
        } else {
            handleMouseDown(event)
        }
        revealEvent?(.mouseUp(selection: selectedRange()))
    }

    // MARK: Keys in Visual

    override func moveLeft(_ sender: Any?) {
        moveCursor(.backward, sender: sender) { super.moveLeft(sender) }
    }

    override func moveRight(_ sender: Any?) {
        moveCursor(.forward, sender: sender) { super.moveRight(sender) }
    }

    override func moveBackward(_ sender: Any?) {
        moveCursor(.backward, sender: sender) { super.moveBackward(sender) }
    }

    override func moveForward(_ sender: Any?) {
        moveCursor(.forward, sender: sender) { super.moveForward(sender) }
    }

    override func moveLeftAndModifySelection(_ sender: Any?) {
        extendSelection(.backward) { super.moveLeftAndModifySelection(sender) }
    }

    override func moveRightAndModifySelection(_ sender: Any?) {
        extendSelection(.forward) { super.moveRightAndModifySelection(sender) }
    }

    override func moveBackwardAndModifySelection(_ sender: Any?) {
        extendSelection(.backward) { super.moveBackwardAndModifySelection(sender) }
    }

    override func moveForwardAndModifySelection(_ sender: Any?) {
        extendSelection(.forward) { super.moveForwardAndModifySelection(sender) }
    }

    override func moveUp(_ sender: Any?) {
        moveVertically(.backward) { super.moveUp(sender) }
    }

    override func moveDown(_ sender: Any?) {
        if moveOutOfCode() {
            return
        }
        moveVertically(.forward) { super.moveDown(sender) }
    }

    override func selectAll(_ sender: Any?) {
        withMovement(.selectAll) { super.selectAll(sender) }
    }

    private func withMovement(_ movement: RevealState.Movement, _ body: () -> Void) {
        explicitMovement = movement
        defer { explicitMovement = nil }
        body()
    }

    private func moveCursor(_ direction: VisualCursor.Direction, sender: Any?, fallback: () -> Void) {
        extensionAnchor = nil
        guard let visual = visualCoordinator else {
            fallback()
            return
        }
        let selection = selectedRange()
        let cursor = visual.cursor(for: string as NSString)
        let target: Int
        if selection.length > 0 {
            target = cursor.settled(restored: direction == .backward ? selection.location : NSMaxRange(selection))
        } else {
            target = cursor.moved(from: selection.location, direction: direction)
        }
        withMovement(.cursorKey) { setSelectedRange(NSRange(location: target, length: 0)) }
        scrollRangeToVisible(selectedRange())
    }

    private func extendSelection(_ direction: VisualCursor.Direction, fallback: () -> Void) {
        guard let visual = visualCoordinator else {
            extensionAnchor = nil
            fallback()
            return
        }
        let selection = selectedRange()
        let anchor: Int
        let head: Int
        if let known = extensionAnchor,
            NSRange(location: min(known.anchor, known.head), length: abs(known.head - known.anchor)) == selection
        {
            (anchor, head) = (known.anchor, known.head)
        } else if selection.length == 0 {
            (anchor, head) = (selection.location, selection.location)
        } else if direction == .forward {
            (anchor, head) = (selection.location, NSMaxRange(selection))
        } else {
            (anchor, head) = (NSMaxRange(selection), selection.location)
        }
        let newHead = visual.cursor(for: string as NSString).moved(from: head, direction: direction, extending: true)
        extensionAnchor = (anchor, newHead)
        let range = NSRange(location: min(anchor, newHead), length: abs(newHead - anchor))
        withMovement(.extendingKey) { setSelectedRange(range) }
        scrollRangeToVisible(NSRange(location: newHead, length: 0))
    }

    // The text system proposes the destination from the layout; the cursor corrects it where the layout has no line
    // to rest on, such as a table or the markers of a list item
    private func moveVertically(_ direction: VisualCursor.Direction, fallback: () -> Void) {
        extensionAnchor = nil
        guard let visual = visualCoordinator, selectedRange().length == 0 else {
            fallback()
            return
        }
        let text = string as NSString
        let start = selectedRange().location
        let column = start - text.lineRange(for: NSRange(location: start, length: 0)).location
        withMovement(.cursorKey) {
            fallback()
            let proposed = selectedRange()
            guard proposed.length == 0 else {
                return
            }
            let cursor = visual.cursor(for: string as NSString)
            var landing = cursor.verticalLanding(proposed: proposed.location, direction: direction, column: column)
            if landing == proposed.location,
                let itemStart = cursor.itemTextStart(movingVerticallyFrom: start, proposed: proposed.location),
                isOnSameLine(itemStart, proposed.location)
            {
                landing = itemStart
            }
            if landing != proposed.location {
                setSelectedRange(NSRange(location: landing, length: 0))
                scrollRangeToVisible(selectedRange())
            }
        }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        reportMarkedText()
    }

    override func unmarkText() {
        super.unmarkText()
        reportMarkedText()
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            revealEvent?(.focusChanged)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            revealEvent?(.focusChanged)
        }
        return resigned
    }

    // Only a keystroke arrives here with no marked text before it: a paste reads the pasteboard, and an input method's
    // commit replaces the marked text
    override func insertText(_ string: Any, replacementRange: NSRange) {
        let hadMarkedText = hasMarkedText()
        super.insertText(string, replacementRange: replacementRange)
        reportMarkedTextIfChanged()
        if !hadMarkedText, replacementRange.location == NSNotFound, Self.text(of: string) == "/" {
            let offset = selectedRange().location - 1
            if mayOpenSlashMenu(at: offset) {
                didTypeSlash?(offset)
            }
        }
    }

    private static func text(of inserted: Any) -> String? {
        (inserted as? String) ?? (inserted as? NSAttributedString)?.string
    }

    private func mayOpenSlashMenu(at offset: Int) -> Bool {
        guard EditRuleGate(mode: editorMode).allowsSlashMenu(circumstances: circumstances()),
            SlashTriggerFilter.mayOpen(slashAt: offset, text: string as NSString)
        else {
            return false
        }
        return SlashTrigger.opens(slashAt: offset, body: nativeBody())
    }

    // The candidate window asks for this right after the marked text changes, before the display of the
    // paragraph being composed has been laid out as source
    override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        if hasMarkedText(), visual?.isVisual == true, let layout = textLayoutManager,
            let contentManager = layout.textContentManager,
            let start = contentManager.location(contentManager.documentRange.location, offsetBy: range.location),
            let end = contentManager.location(start, offsetBy: range.length),
            let textRange = NSTextRange(location: start, end: end)
        {
            layout.ensureLayout(for: textRange)
        }
        return super.firstRect(forCharacterRange: range, actualRange: actualRange)
    }

    private func reportMarkedText() {
        let marked = hasMarkedText() ? markedRange() : nil
        reportedMarkedRange = marked
        let paragraph = marked.map { (string as NSString).paragraphRange(for: $0) } ?? NSRange(location: 0, length: 0)
        revealEvent?(.markedTextChanged(marked: marked, paragraph: paragraph, selection: selectedRange()))
    }

    // An input method can leave the composition by replacing or deleting the marked text without calling
    // `unmarkText`, so every edit checks that the marked text is still there
    private func reportMarkedTextIfChanged() {
        let marked = hasMarkedText() ? markedRange() : nil
        guard marked != reportedMarkedRange else {
            return
        }
        reportMarkedText()
    }

    private func handleMouseDown(_ event: NSEvent) {
        let click = ClickEvent(clickCount: event.clickCount, modifiers: Set(event.modifierFlags))
        let point = convert(event.locationInWindow, from: nil)
        guard !hasMarkedText(), EditorClick.canAct(click), let index = characterIndex(at: point),
            click.modifiers == [.command] || EditorClick.mayContainCheckbox(line: line(containing: index)),
            let styling = stylingForClick?()
        else {
            super.mouseDown(with: event)
            return
        }
        let action = EditorClick.mouseDown(
            click,
            checkbox: styling.checkbox(at: index),
            link: styling.link(at: index)
        )
        switch action {
        case .openLink(let link):
            window?.makeFirstResponder(self)
            openLink?(link)
        case .trackCheckbox(let checkbox):
            window?.makeFirstResponder(self)
            track(checkbox, from: event) { styling.checkbox(at: $0) }
        case .passThrough:
            super.mouseDown(with: event)
        }
    }

    // Clicks in Visual read the model, so a click right after typing parses nothing; the model answers for the
    // text as it is now or not at all
    private func handleVisualMouseDown(_ event: NSEvent, in visual: VisualEditorCoordinator) {
        extensionAnchor = nil
        let click = ClickEvent(clickCount: event.clickCount, modifiers: Set(event.modifierFlags))
        let point = convert(event.locationInWindow, from: nil)
        if !hasMarkedText(), handleGridClick(click, at: point, in: visual) {
            return
        }
        guard !hasMarkedText(), EditorClick.canAct(click), let index = characterIndex(at: point) else {
            passClickThrough(event, click: click, point: point)
            return
        }
        if !visual.model.isCurrent,
            click.modifiers == [.command] || EditorClick.mayContainCheckbox(line: line(containing: index))
        {
            _ = stylingForClick?()
        }
        switch EditorClick.mouseDown(click, checkbox: visual.checkbox(hitting: index), link: visual.link(at: index)) {
        case .openLink(let link):
            window?.makeFirstResponder(self)
            openLink?(link)
        case .trackCheckbox(let checkbox):
            window?.makeFirstResponder(self)
            track(checkbox, from: event) { [weak visual] released in visual?.checkbox(hitting: released) }
        case .passThrough:
            passClickThrough(event, click: click, point: point)
        }
    }

    // The grid never takes the mouse, so a click on it is read here: `⌘` on a link opens it, any other click shows the
    // table's source with the cursor at the clicked character of the cell. Returns whether the click was on a grid
    private func handleGridClick(_ click: ClickEvent, at point: NSPoint, in visual: VisualEditorCoordinator) -> Bool {
        guard click.modifiers.isEmpty || click.modifiers == [.command], let hit = visual.gridHit(at: point) else {
            return false
        }
        window?.makeFirstResponder(self)
        if click.modifiers == [.command], let link = hit.cell.link {
            openLink?(link)
            return true
        }
        var offset = visual.sourceOffset(of: hit)
        if offset == nil, stylingForClick?() != nil {
            offset = visual.sourceOffset(of: hit)
        }
        setSelectedRange(NSRange(location: offset ?? hit.offset, length: 0))
        return true
    }

    // The text view puts the cursor at the nearest insertion point, which can be inside a run of hidden markers
    private func passClickThrough(_ event: NSEvent, click: ClickEvent, point: NSPoint) {
        super.mouseDown(with: event)
        guard let visual = visualCoordinator, click.clickCount == 1, !click.modifiers.contains(.shift),
            selectedRange().length == 0
        else {
            return
        }
        let cursor = visual.cursor(for: string as NSString)
        let location = selectedRange().location
        guard !cursor.isRestingPlace(location) else {
            return
        }
        let landing: Int
        if let index = characterIndex(at: point), let frame = frame(ofCharacterAt: index) {
            let character = (string as NSString).rangeOfComposedCharacterSequence(at: index)
            landing = cursor.clickLanding(onCharacter: character, isRightHalf: point.x > frame.midX)
        } else {
            landing = cursor.clickLanding(onCharacter: NSRange(location: location, length: 0), isRightHalf: true)
        }
        setSelectedRange(NSRange(location: landing, length: 0))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        visual?.appearanceDidChange()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea {
            removeTrackingArea(pointerTrackingArea)
        }
        let area = makePointerTrackingArea()
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updatePointer()
    }

    override func cursorUpdate(with event: NSEvent) {
        super.cursorUpdate(with: event)
        updatePointer()
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updatePointer()
    }

    func updatePointer() {
        guard let point = pointerLocation() else {
            return
        }
        if let visual, visual.isVisual {
            updateVisualPointer(at: point, in: visual)
            return
        }
        let hit =
            hasMarkedText()
            ? nil
            : characterIndex(at: point).flatMap { index in
                stylingForPointer?().map { (checkbox: $0.checkbox(at: index), link: $0.link(at: index)) }
            }
        setPointer(
            EditorPointer.at(modifiers: Set(NSEvent.modifierFlags), checkbox: hit?.checkbox, link: hit?.link)
        )
    }

    private func updateVisualPointer(at point: NSPoint, in visual: VisualEditorCoordinator) {
        if !hasMarkedText(), let hit = visual.gridHit(at: point) {
            setPointer(EditorPointer.at(modifiers: Set(NSEvent.modifierFlags), checkbox: nil, link: hit.cell.link))
            return
        }
        guard !hasMarkedText(), let index = characterIndex(at: point) else {
            setPointer(.text)
            return
        }
        setPointer(
            EditorPointer.at(
                modifiers: Set(NSEvent.modifierFlags),
                symbolAt: index,
                in: visual.model,
                revealed: visual.revealed,
                link: visual.link(at: index)
            )
        )
    }

    private func line(containing index: Int) -> String {
        let text = string as NSString
        return text.substring(with: text.lineRange(for: NSRange(location: index, length: 0)))
    }

    // NSTextView.mouseDown runs its own loop until the button is released, so a checkbox click is decided here
    // and only a drag hands the event over
    private func track(
        _ checkbox: TaskCheckbox,
        from event: NSEvent,
        checkboxAt: @MainActor (Int) -> TaskCheckbox?
    ) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        // A reload that replaces the text during the click invalidates the checkbox that was hit
        let textAtMouseDown = string
        switch waitForRelease(in: window, from: convert(event.locationInWindow, from: nil)) {
        case .drag:
            super.mouseDown(with: event)
        case nil:
            break
        case .release(let point):
            let released = characterIndex(at: point).flatMap { checkboxAt($0) }
            if string == textAtMouseDown, EditorClick.mouseUp(tracking: checkbox, checkbox: released) {
                toggle(checkbox)
            }
        }
    }

    private func toggle(_ checkbox: TaskCheckbox) {
        guard let edit = checkbox.toggle(in: string) else {
            return
        }
        apply(edit)
    }

    // One undo step with its own name; Visual mode's checkbox clicks arrive here too
    func apply(_ edit: TextEdit) {
        guard let storage = textContentStorage?.textStorage else {
            return
        }
        breakUndoCoalescing()
        isAppEdit = true
        defer { isAppEdit = false }
        if shouldChangeText(in: edit.range, replacementString: edit.replacement) {
            storage.replaceCharacters(in: edit.range, with: edit.replacement)
            didChangeText()
            undoManager?.setActionName(String(localized: "Toggle Checkbox"))
        }
        breakUndoCoalescing()
    }
}
