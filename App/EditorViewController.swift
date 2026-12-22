import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorViewController: NSViewController, NSTextViewDelegate {
    private let session: EditorSession
    private let textView: EditorTextView
    private let coordinator: VisualEditorCoordinator
    private let slashMenu: SlashMenuController
    private let scrollView = NSScrollView()
    private let formatBarView = FormatBarView()
    private var formatBarHeight: NSLayoutConstraint?
    private var formatBarState: FormatBar.State?
    private var showsFormatBar = UserSettings.defaultShowsFormatBar
    private let bannerView = BannerView()
    private let folderNoticeView = BannerView()
    private let bannerStack = NSStackView()
    private let placeholderLabel = NSTextField(wrappingLabelWithString: "")
    private let placeholderButton = NSButton()
    private let placeholderStack = NSStackView()
    private var placeholderAction: (@MainActor () -> Void)?
    private let pipeline = StylingPipeline()
    // Separate from the window's, which the switcher's fields use, so undo in a field never reaches the hidden note
    private let editorUndoManager = UndoManager()
    private var theme = EditorTheme(
        textFont: UserSettings.defaultTextFont,
        codeFont: UserSettings.defaultCodeFont,
        size: UserSettings.defaultFontSize
    )
    private var latestStyling: (styling: MarkdownStyling, generation: Int)?
    private var appliedRevision = 0
    // A shown note places the selection itself, whatever key opened it
    private var isApplyingReload = false
    private var mode = NoteOpenMode.markdown
    private var hidesScrollBars = UserSettings.defaultHidesScrollBars
    private var observationTask: Task<Void, Never>?
    var revealNote: (@MainActor (NotePath) -> Void)?
    var chooseNotesFolder: (@MainActor () -> Void)?
    var requestHide: (@MainActor () -> Void)?
    var formatBarMenuClosed: (@MainActor () -> Void)? {
        get { formatBarView.onMenuClosed }
        set { formatBarView.onMenuClosed = newValue }
    }
    var canChooseNotesFolder = false {
        didSet { render() }
    }

    init(session: EditorSession) {
        self.session = session
        let textView = EditorTextView(usingTextLayoutManager: true)
        guard let coordinator = VisualEditorCoordinator(textView: textView) else {
            fatalError("A text view created for TextKit 2 always has a content storage")
        }
        self.textView = textView
        self.coordinator = coordinator
        slashMenu = SlashMenuController(textView: textView)
        coordinator.theme = theme
        super.init(nibName: nil, bundle: nil)
    }

    private var textGeneration: Int {
        coordinator.generation
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("EditorViewController is created in code only")
    }

    var focusTarget: NSView? {
        showsNote ? textView : nil
    }

    private var hasFocus: Bool {
        guard let focusTarget, let responder = view.window?.firstResponder as? NSView else {
            return false
        }
        return responder.isDescendant(of: focusTarget)
    }

    private var showsNote: Bool {
        placeholderStack.isHidden
    }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: NotesPanel.defaultSize))
        configureTextView()
        configurePlaceholder()
        bannerStack.orientation = .vertical
        bannerStack.alignment = .width
        bannerStack.spacing = 0
        bannerStack.setViews([bannerView, folderNoticeView], in: .top)
        folderNoticeView.hide()
        bannerStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        placeholderStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        view.addSubview(bannerStack)
        view.addSubview(placeholderStack)
        formatBarView.translatesAutoresizingMaskIntoConstraints = false
        formatBarView.onCommand = { [weak self] command in self?.formatBarPerformed(command) }
        formatBarView.isHidden = true
        view.addSubview(formatBarView)
        let formatBarHeight = formatBarView.heightAnchor.constraint(equalToConstant: 0)
        self.formatBarHeight = formatBarHeight
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bannerStack.topAnchor.constraint(equalTo: guide.topAnchor),
            bannerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bannerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: bannerStack.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: formatBarView.topAnchor),
            formatBarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            formatBarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            formatBarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            formatBarHeight,
            placeholderStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            placeholderStack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            placeholderStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            placeholderStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
        pipeline.onStyled = { [weak self] delivery in
            self?.handle(delivery)
        }
        coordinator.isComposing = { [weak self] in self?.textView.hasMarkedText() ?? false }
        coordinator.followUp = { [weak self] in self?.textDidEdit() }
        textView.revealEvent = { [weak self] event in
            if case .focusChanged = event {
                self?.slashMenu.close()
            }
            self?.coordinator.handle(event)
        }
        textView.willChange = { [weak self] range, replacement in
            self?.coordinator.announceEdit(range: range, replacement: replacement)
            self?.slashMenu.willChange(range: range, replacementLength: (replacement as NSString).length)
        }
        textView.didTypeSlash = { [weak self] offset in self?.slashMenu.open(slashAt: offset) }
        textView.undoStepStarting = { [weak self] in self?.slashMenu.close() }
        textView.visual = coordinator
        textView.observeUndoManager(editorUndoManager)
        textView.stylingForClick = { [weak self] in self?.stylingMatchingText() }
        textView.stylingForPointer = { [weak self] in
            guard let self, let latestStyling, latestStyling.generation == textGeneration else {
                return nil
            }
            return latestStyling.styling
        }
        textView.openLink = { [weak self] link in self?.open(link) }
        session.onReload = { [weak self] reload in
            self?.apply(reload)
        }
        session.currentPosition = { [weak self] in
            guard let self else {
                return nil
            }
            let selection = textView.selectedRange()
            return NotePosition(
                topOffset: currentTopSourceOffset(),
                selection: selection.location..<(selection.location + selection.length)
            )
        }
        session.onModeChange = { [weak self] mode in
            self?.switchMode(to: mode)
        }
        render()
        observationTask = Task { [weak self, session] in
            for await _ in Observations({ (session.content, session.banner) }) {
                guard let self else {
                    return
                }
                self.render()
            }
        }
    }

    func showFolderNotice(_ message: String?) {
        guard let message else {
            folderNoticeView.hide()
            return
        }
        folderNoticeView.show(message: message)
    }

    func setHidesScrollBars(_ hidesScrollBars: Bool) {
        self.hidesScrollBars = hidesScrollBars
        scrollView.setHidesScrollBars(hidesScrollBars)
    }

    func setShowsFormatBar(_ showsFormatBar: Bool) {
        guard self.showsFormatBar != showsFormatBar else {
            return
        }
        self.showsFormatBar = showsFormatBar
        updateVisibility()
    }

    var isFormatBarMenuOpen: Bool {
        formatBarView.isMenuOpen
    }

    /// Closes the slash menu and cancels the format bar's pull-downs
    func dismissTransientUI() {
        slashMenu.close()
        formatBarView.cancelTracking()
    }

    var previewTheme: PreviewTheme {
        PreviewTheme(editorTheme: theme)
    }

    func configure(textFont: TextFont, codeFont: CodeFont, size: Int) {
        theme = EditorTheme(textFont: textFont, codeFont: codeFont, size: size)
        coordinator.theme = theme
        resetTypingAttributes()
        guard let storage = textView.textContentStorage?.textStorage, storage.length > 0 else {
            return
        }
        restyleEverything()
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        coordinator.performFollowUp()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        // An edit moves the selection too, and reports it through its own event
        guard !coordinator.hasPendingEdit, !isApplyingReload else {
            return
        }
        if !textView.hasMarkedText() {
            slashMenu.update()
        }
        coordinator.handle(.selectionChanged(textView.selectedRange(), selectionMovement()))
        updateFormatBar()
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        editorUndoManager
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if slashMenu.isOpen, let key = slashMenuKey(for: commandSelector), slashMenu.handle(key) {
            return true
        }
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)) where !slashMenu.isOpen:
            requestHide?()
            return true
        default:
            return false
        }
    }

    // MARK: Private helpers

    private func slashMenuKey(for commandSelector: Selector) -> SlashMenu.Key? {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)): .up
        case #selector(NSResponder.moveDown(_:)): .down
        // ⇧Return arrives as `insertNewline:` with the modifier only on the event
        case #selector(NSResponder.insertNewline(_:)): textView.isShiftReturnEvent ? .otherCommand : .returnKey
        case #selector(NSResponder.insertTab(_:)): .tab
        case #selector(NSResponder.cancelOperation(_:)): .escape
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertBacktab(_:)): .otherCommand
        default: nil
        }
    }

    private func configureTextView() {
        textView.delegate = self
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = EditorTheme.contentInset
        textView.drawsBackground = false
        textView.setAccessibilityLabel(String(localized: "Note text"))
        resetTypingAttributes()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textViewWillSwitchToTextKit1),
            name: NSTextView.willSwitchToNSLayoutManagerNotification,
            object: textView
        )
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = !UserSettings.defaultHidesScrollBars
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
    }

    private func configurePlaceholder() {
        placeholderLabel.alignment = .center
        placeholderLabel.textColor = .secondaryLabelColor
        placeholderButton.bezelStyle = .rounded
        placeholderButton.target = self
        placeholderButton.action = #selector(placeholderButtonPressed)
        placeholderStack.setViews([placeholderLabel, placeholderButton], in: .center)
        placeholderStack.orientation = .vertical
        placeholderStack.spacing = 12
    }

    // The text is replaced in the same main-actor turn as the session's swap, so no keystroke lands in between
    private func apply(_ reload: NoteReload) {
        slashMenu.close()
        isApplyingReload = true
        defer { isApplyingReload = false }
        let text = reload.text
        let nsText = text as NSString
        let hadFocus = hasFocus
        let requested: NSRange
        switch reload.selection {
        case .keep:
            requested = textView.selectedRange()
        case .start:
            requested = NSRange(location: 0, length: 0)
        case .end:
            requested = NSRange(location: nsText.length, length: 0)
        case .restore(let position):
            requested = NSRange(location: position.selection.lowerBound, length: position.selection.count)
        }
        resetTypingAttributes()
        let styling = pipeline.styleNow(text)
        coordinator.setVisual(reload.mode == .visual, redraws: false)
        coordinator.replaceText(with: text, styling: styling)
        let location = min(requested.location, nsText.length)
        var selection = snappedToCharacterBoundaries(
            NSRange(location: location, length: min(requested.length, nsText.length - location)),
            in: nsText
        )
        if coordinator.isVisual {
            selection = settled(selection, for: reload.selection, in: nsText)
        }
        textView.setSelectedRange(selection)
        textView.undoManager?.removeAllActions()
        textView.resetUndoSelectionLog()
        if case .keep = reload.selection {
            coordinator.handle(.noteReloaded)
        } else {
            coordinator.handle(.noteShown(isEmpty: text.isEmpty))
        }
        coordinator.handle(.selectionChanged(selection, .programmatic))
        appliedRevision = reload.revision
        mode = reload.mode
        applyStyling(styling, generation: textGeneration)
        updateVisibility()
        if case .restore(let position) = reload.selection, case .note = session.content {
            restoreScrollPosition(position)
        }
        if hadFocus {
            view.window?.makeFirstResponder(focusTarget)
        }
    }

    // The cursor never rests among hidden characters; a note that opens without a position starts after the markers
    // it begins with
    private func settled(_ range: NSRange, for source: NoteReload.Selection, in text: NSString) -> NSRange {
        let cursor = coordinator.cursor(for: text)
        switch source {
        case .keep:
            return range
        case .start:
            return NSRange(location: cursor.openingOffset, length: 0)
        case .end, .restore:
            let start = cursor.settled(restored: range.location)
            return NSRange(location: start, length: max(0, NSMaxRange(range) - start))
        }
    }

    private func restoreScrollPosition(_ position: NotePosition) {
        // The placeholder is still shown until the next render, and scrolling needs a laid out text view
        placeholderStack.isHidden = true
        updateVisibility()
        view.layoutSubtreeIfNeeded()
        textView.scroll(toCharacterOffset: position.topOffset)
    }

    // A restored offset can fall inside a surrogate pair or a combined character after the text changed elsewhere
    private func snappedToCharacterBoundaries(_ range: NSRange, in text: NSString) -> NSRange {
        let start =
            range.location < text.length
            ? text.rangeOfComposedCharacterSequence(at: range.location).location : range.location
        let end = NSMaxRange(range)
        var snappedEnd = end
        if end < text.length {
            let containing = text.rangeOfComposedCharacterSequence(at: end)
            if containing.location < end {
                snappedEnd = NSMaxRange(containing)
            }
        }
        return NSRange(location: start, length: max(0, snappedEnd - start))
    }

    // The selection that changes outside an edit comes from a key, the mouse or the app itself
    private func selectionMovement() -> RevealState.Movement {
        if let explicit = textView.explicitMovement {
            return explicit
        }
        guard let event = NSApp.currentEvent, event.type == .keyDown else {
            return .programmatic
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command, event.charactersIgnoringModifiers == "a" {
            return .selectAll
        }
        return modifiers.contains(.shift) ? .extendingKey : .cursorKey
    }

    func perform(_ command: FormatCommand) {
        guard showsNote else {
            return
        }
        textView.perform(command)
    }

    /// The formats at the selection for the action menu, or `nil` when no note is shown
    func formatState() -> FormatState? {
        guard showsNote else {
            return nil
        }
        return FormatState(selection: textView.selectedRange(), model: coordinator.model)
    }

    func copyAsMarkdown() {
        let body = textView.string
        let selection = textView.selectedRange()
        let markup =
            coordinator.model.markupMatchingText(for: selection)
            ?? .unparsed(utf16Length: (body as NSString).length)
        let markdown = VisualPasteboard.markdown(selection: selection, body: body, mode: mode, markup: markup)
        VisualPasteboardWriter.writeMarkdownOnly(markdown, to: .general)
    }

    private func currentTopSourceOffset() -> Int {
        textView.topCharacterOffset() ?? 0
    }

    private func switchMode(to newMode: NoteOpenMode) {
        guard newMode != mode else {
            return
        }
        slashMenu.close()
        let hadFocus = hasFocus
        let top = currentTopSourceOffset()
        mode = newMode
        if newMode == .visual, coordinator.model.styling == nil {
            coordinator.install(pipeline.styleNow(textView.string))
        }
        coordinator.setVisual(newMode == .visual)
        updateVisibility()
        view.layoutSubtreeIfNeeded()
        textView.scroll(toCharacterOffset: top)
        if hadFocus {
            view.window?.makeFirstResponder(focusTarget)
        }
    }

    private func updateVisibility() {
        scrollView.isHidden = !showsNote
        updateFormatBar()
    }

    // The bar's states come from the model's index lookups, so a refresh is cheap enough for every edit and move
    private func updateFormatBar() {
        let isVisible = showsFormatBar && showsNote
        formatBarView.isHidden = !isVisible
        formatBarHeight?.constant = isVisible ? FormatBarView.height : 0
        guard isVisible else {
            formatBarState = nil
            return
        }
        let state = FormatBar.State(
            formatState: FormatState(selection: textView.selectedRange(), model: coordinator.model),
            previous: formatBarState
        )
        formatBarState = state
        formatBarView.apply(state)
    }

    // The bar never takes the focus; this keeps the editor first responder when a click or a menu moved it
    private func formatBarPerformed(_ command: FormatCommand) {
        perform(command)
        if !hasFocus, let target = focusTarget, view.window?.isKeyWindow == true {
            view.window?.makeFirstResponder(target)
        }
    }

    // Runs once per edit, after the storage finished processing it; undo and redo arrive here too
    private func textDidEdit() {
        coordinator.handle(.edited(selection: textView.selectedRange()))
        slashMenu.update()
        updateFormatBar()
        let text = textView.string
        session.edit(text, revision: appliedRevision)
        pipeline.request(text, generation: textGeneration)
    }

    private func handle(_ delivery: StylingPipeline.Delivery) {
        guard coordinator.accept(delivery.styling, generation: delivery.generation) else {
            return
        }
        if delivery.generation == textGeneration {
            applyStyling(delivery.styling, generation: delivery.generation)
        } else if coordinator.isVisual, let storage = textView.textContentStorage?.textStorage,
            let runs = StylingApplication.shiftedRuns(
                of: coordinator.model,
                hasMarkedText: textView.hasMarkedText(),
                storageLength: storage.length
            )
        {
            write(runs, to: storage, treatsStoredRunsAsUnknown: false)
        }
        textView.updatePointer()
        updateFormatBar()
    }

    private func restyleEverything() {
        let styling = pipeline.styleNow(textView.string)
        coordinator.install(styling)
        applyStyling(styling, generation: textGeneration, treatsStoredRunsAsUnknown: true)
    }

    private func resetTypingAttributes() {
        textView.typingAttributes = theme.baseAttributes
    }

    // Writes only the runs whose style differs from what the text already carries
    private func applyStyling(_ styling: MarkdownStyling, generation: Int, treatsStoredRunsAsUnknown: Bool = false) {
        if generation == textGeneration {
            latestStyling = (styling, generation)
        }
        guard let contentStorage = textView.textContentStorage, let storage = contentStorage.textStorage,
            StylingApplication.canApply(
                generation: generation,
                current: textGeneration,
                hasMarkedText: textView.hasMarkedText(),
                runsEnd: styling.runs.last.map { $0.range.location + $0.range.length } ?? 0,
                storageLength: storage.length
            )
        else {
            return
        }
        write(styling.runs, to: storage, treatsStoredRunsAsUnknown: treatsStoredRunsAsUnknown)
        textView.typingAttributes = theme.attributes(
            for: StylingApplication.typingKinds(runs: styling.runs, caret: textView.selectedRange().location)
        )
    }

    private func write(_ runs: [StyleRun], to storage: NSTextStorage, treatsStoredRunsAsUnknown: Bool) {
        guard let contentStorage = textView.textContentStorage else {
            return
        }
        let current = treatsStoredRunsAsUnknown ? [] : storedRuns(in: storage)
        let changes = StyleRuns.differences(current: current, target: runs)
        guard !changes.isEmpty else {
            return
        }
        contentStorage.performEditingTransaction {
            storage.beginEditing()
            for run in changes {
                storage.setAttributes(theme.attributes(for: run.kinds), range: run.range)
            }
            storage.endEditing()
        }
        coordinator.refreshCaret()
    }

    private func storedRuns(in storage: NSTextStorage) -> [(range: NSRange, kinds: SpanKinds?)] {
        var runs: [(range: NSRange, kinds: SpanKinds?)] = []
        storage.enumerateAttribute(EditorTheme.styleKey, in: NSRange(location: 0, length: storage.length)) {
            value,
            range,
            _ in
            runs.append((range, (value as? NSNumber).map { SpanKinds(rawValue: $0.uint32Value) }))
        }
        return runs
    }

    // A parse that has not landed yet leaves the styling older than the text; styling synchronously makes the
    // click act on what the user sees
    private func stylingMatchingText() -> MarkdownStyling {
        if let latestStyling, latestStyling.generation == textGeneration {
            return latestStyling.styling
        }
        #if DEBUG
            coordinator.editCheck.recordSynchronousParse(causedByEdit: !coordinator.model.isCurrent)
        #endif
        let styling = pipeline.styleNow(textView.string)
        coordinator.install(styling)
        applyStyling(styling, generation: textGeneration)
        return styling
    }

    private func open(_ link: LinkSpan) {
        Task { [session] in
            switch await session.openLink(link.destination) {
            case .external(let url):
                NSWorkspace.shared.open(url)
            case .unavailable:
                NSSound.beep()
            case .opened, .ignored:
                break
            }
        }
    }

    @objc private func textViewWillSwitchToTextKit1(_ notification: Notification) {
        assertionFailure("The editor fell back to TextKit 1; something touched layoutManager")
    }

    private func render() {
        renderBanner(session.banner)
        switch session.content {
        case .loading:
            showPlaceholder(String(localized: "Loading…"))
        case .noFolder:
            if canChooseNotesFolder {
                showPlaceholder(
                    String(localized: "The notes folder is not set or cannot be reached."),
                    buttonTitle: String(localized: "Choose Notes Folder…"),
                    action: { [weak self] in self?.chooseNotesFolder?() }
                )
            } else {
                showPlaceholder(String(localized: "No notes folder is set."))
            }
        case .tooLarge(let path):
            showPlaceholder(
                String(localized: "This note is larger than 1 MiB and is not opened in the editor."),
                buttonTitle: String(localized: "Show in Finder"),
                action: { [weak self] in self?.revealNote?(path) }
            )
        case .unreadable(let path):
            showPlaceholder(
                String(localized: "This note is not valid UTF-8 text and cannot be opened."),
                buttonTitle: String(localized: "Show in Finder"),
                action: { [weak self] in self?.revealNote?(path) }
            )
        case .downloading:
            showPlaceholder(String(localized: "Downloading…"))
        case .note:
            placeholderStack.isHidden = true
            updateVisibility()
        }
    }

    private func showPlaceholder(
        _ message: String,
        buttonTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        placeholderStack.isHidden = false
        updateVisibility()
        placeholderLabel.stringValue = message
        placeholderButton.title = buttonTitle ?? ""
        placeholderButton.isHidden = buttonTitle == nil
        placeholderAction = action
    }

    private func renderBanner(_ banner: EditorSession.Banner?) {
        guard let banner else {
            bannerView.hide()
            return
        }
        switch banner {
        case .saveFailed:
            bannerView.show(message: NoteInfoStatus.saveFailed.text)
        case .conflictSaved(let path):
            bannerView.show(
                message: String(localized: "The note changed elsewhere. The other version is kept in a conflict note."),
                buttonTitle: String(localized: "Open Conflict Note"),
                action: { [session] in
                    // Every failure to open is reported by the session's banner, so the result adds nothing
                    Task { try? await session.open(path) }
                }
            )
        case .deletedElsewhere:
            bannerView.show(
                message: String(localized: "This note was deleted elsewhere. Your text is kept here."),
                buttonTitle: String(localized: "Save as New Note"),
                action: { [session] in
                    Task { await session.saveAsNewNote() }
                }
            )
        case .leaveRefused:
            bannerView.show(
                message: String(localized: "The note could not be saved, so it stays open.")
            )
        }
    }

    @objc private func placeholderButtonPressed() {
        placeholderAction?()
    }
}
