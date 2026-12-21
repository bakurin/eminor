import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorViewController: NSViewController, NSTextViewDelegate {
    private let session: EditorSession
    private let textView = EditorTextView(usingTextLayoutManager: true)
    private let scrollView = NSScrollView()
    private let bannerView = BannerView()
    private let folderNoticeView = BannerView()
    private let bannerStack = NSStackView()
    private let placeholderLabel = NSTextField(wrappingLabelWithString: "")
    private let placeholderButton = NSButton()
    private let placeholderStack = NSStackView()
    private var placeholderAction: (@MainActor () -> Void)?
    private let pipeline = StylingPipeline()
    private let previewPipeline = PreviewPipeline()
    private var previewController: PreviewViewController?
    // Separate from the window's, which the switcher's fields use, so undo in a field never reaches the hidden note
    private let editorUndoManager = UndoManager()
    private var theme = EditorTheme(font: .monospaced, size: UserSettings.defaultFontSize)
    private var textGeneration = 0
    private var latestStyling: (styling: MarkdownStyling, generation: Int)?
    private var appliedRevision = 0
    private var mode = NoteOpenMode.markdown
    private var hidesScrollBars = UserSettings.defaultHidesScrollBars
    private var isEditorStylingStale = false
    // A note that opened in Preview has no cursor of the user's yet, so leaving Preview places it at the top block
    private var placesCursorAtTopBlock = false
    private var observationTask: Task<Void, Never>?
    var revealNote: (@MainActor (NotePath) -> Void)?
    var chooseNotesFolder: (@MainActor () -> Void)?
    var requestHide: (@MainActor () -> Void)?
    var canChooseNotesFolder = false {
        didSet { render() }
    }

    init(session: EditorSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("EditorViewController is created in code only")
    }

    var focusTarget: NSView? {
        guard showsNote else {
            return nil
        }
        return mode == .visual ? previewController?.textView : textView
    }

    private var hasFocus: Bool {
        guard let focusTarget else {
            return false
        }
        // A table cell in the preview is a focusable view of its own inside the preview
        guard let responder = view.window?.firstResponder as? NSView else {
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
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bannerStack.topAnchor.constraint(equalTo: guide.topAnchor),
            bannerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bannerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: bannerStack.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            placeholderStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            placeholderStack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            placeholderStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            placeholderStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
        pipeline.onStyled = { [weak self] styling, generation in
            self?.applyStyling(styling, generation: generation)
            self?.textView.updatePointer()
        }
        textView.stylingForClick = { [weak self] in self?.stylingMatchingText() }
        textView.stylingForPointer = { [weak self] in
            guard let self, let latestStyling, latestStyling.generation == textGeneration else {
                return nil
            }
            return latestStyling.styling
        }
        textView.openLink = { [weak self] link in self?.open(link) }
        previewPipeline.onRendered = { [weak self] document, generation in
            self?.applyRendered(document, generation: generation)
        }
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
                selection: placesCursorAtTopBlock ? nil : selection.location..<(selection.location + selection.length)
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
        previewController?.setHidesScrollBars(hidesScrollBars)
        scrollView.setHidesScrollBars(hidesScrollBars)
    }

    var previewTheme: PreviewTheme {
        PreviewTheme(editorTheme: theme)
    }

    func configure(font: EditorFont, size: Int) {
        theme = EditorTheme(font: font, size: size)
        resetTypingAttributes()
        previewController?.retheme(PreviewTheme(editorTheme: theme))
        guard let storage = textView.textContentStorage?.textStorage, storage.length > 0 else {
            return
        }
        guard mode == .markdown else {
            isEditorStylingStale = true
            return
        }
        textGeneration += 1
        applyStyling(
            pipeline.styleNow(textView.string),
            generation: textGeneration,
            treatsStoredRunsAsUnknown: true
        )
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        textGeneration += 1
        let text = textView.string
        session.edit(text, revision: appliedRevision)
        // In Preview the text changes only through a checkbox toggle, undo or redo; edits in Edit queue no preview
        // render
        if mode == .visual {
            isEditorStylingStale = true
            previewPipeline.request(text, generation: textGeneration)
        } else {
            pipeline.request(text, generation: textGeneration)
        }
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        editorUndoManager
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            requestHide?()
            return true
        default:
            return false
        }
    }

    // MARK: Private helpers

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
        let text = reload.text
        let topSourceOffset: Int
        switch reload.selection {
        case .keep:
            topSourceOffset = currentTopSourceOffset()
        case .restore(let position):
            topSourceOffset = position.topOffset
        case .start, .end:
            topSourceOffset = 0
        }
        let hadFocus = hasFocus
        let selection: NSRange
        switch reload.selection {
        case .keep:
            selection = textView.selectedRange()
        case .start:
            selection = NSRange(location: 0, length: 0)
        case .end:
            selection = NSRange(location: (text as NSString).length, length: 0)
        case .restore(let position):
            let range = position.selection ?? 0..<0
            selection = NSRange(location: range.lowerBound, length: range.count)
        }
        textGeneration += 1
        resetTypingAttributes()
        textView.string = text
        let length = (text as NSString).length
        let location = min(selection.location, length)
        let clamped = NSRange(location: location, length: min(selection.length, length - location))
        textView.setSelectedRange(snappedToCharacterBoundaries(clamped, in: text as NSString))
        textView.undoManager?.removeAllActions()
        appliedRevision = reload.revision
        mode = reload.mode
        if reload.mode == .visual {
            if !reload.selection.hasUserCursor {
                placesCursorAtTopBlock = true
            }
            isEditorStylingStale = true
            ensurePreview().show(
                previewPipeline.renderNow(text),
                generation: textGeneration,
                topSourceOffset: topSourceOffset
            )
        } else {
            placesCursorAtTopBlock = false
            isEditorStylingStale = false
            applyStyling(pipeline.styleNow(text), generation: textGeneration)
        }
        updateVisibility()
        if case .restore(let position) = reload.selection, reload.mode == .markdown, case .note = session.content {
            restoreScrollPosition(position, textLength: length)
        }
        if hadFocus {
            view.window?.makeFirstResponder(focusTarget)
        }
    }

    private func restoreScrollPosition(_ position: NotePosition, textLength: Int) {
        // The placeholder is still shown until the next render, and scrolling needs a laid out text view
        placeholderStack.isHidden = true
        updateVisibility()
        view.layoutSubtreeIfNeeded()
        if position.selection == nil {
            textView.setSelectedRange(NSRange(location: min(position.topOffset, textLength), length: 0))
        }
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

    private func applyRendered(_ document: PreviewDocument, generation: Int) {
        guard mode == .visual, generation == textGeneration, let previewController else {
            return
        }
        previewController.show(document, generation: generation)
        previewController.textView.updatePointer()
    }

    private func currentTopSourceOffset() -> Int {
        if mode == .visual {
            return previewController?.textView.topSourceOffset ?? 0
        }
        return textView.topCharacterOffset() ?? 0
    }

    private func switchMode(to newMode: NoteOpenMode) {
        guard newMode != mode else {
            return
        }
        let hadFocus = hasFocus
        let top = currentTopSourceOffset()
        mode = newMode
        if newMode == .visual {
            let preview = ensurePreview()
            if preview.textView.documentGeneration != textGeneration || preview.textView.document == nil {
                preview.show(
                    previewPipeline.renderNow(textView.string),
                    generation: textGeneration,
                    topSourceOffset: top
                )
            }
            updateVisibility()
            view.layoutSubtreeIfNeeded()
            preview.textView.scroll(toSourceOffset: top)
        } else {
            if isEditorStylingStale || latestStyling?.generation != textGeneration {
                applyStyling(
                    pipeline.styleNow(textView.string),
                    generation: textGeneration,
                    treatsStoredRunsAsUnknown: isEditorStylingStale
                )
                isEditorStylingStale = false
            }
            if placesCursorAtTopBlock {
                textView.setSelectedRange(NSRange(location: min(top, (textView.string as NSString).length), length: 0))
                placesCursorAtTopBlock = false
            }
            updateVisibility()
            view.layoutSubtreeIfNeeded()
            textView.scroll(toCharacterOffset: top)
        }
        if hadFocus {
            view.window?.makeFirstResponder(focusTarget)
        }
    }

    private func ensurePreview() -> PreviewViewController {
        if let previewController {
            return previewController
        }
        let controller = PreviewViewController(
            theme: PreviewTheme(editorTheme: theme),
            hidesScrollBars: hidesScrollBars
        )
        addChild(controller)
        let preview = controller.view
        preview.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(preview, positioned: .below, relativeTo: bannerStack)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: bannerStack.bottomAnchor),
            preview.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            preview.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        controller.textView.requestHide = { [weak self] in self?.requestHide?() }
        controller.textView.sharedUndoManager = editorUndoManager
        controller.textView.openLink = { [weak self] link in self?.open(link) }
        controller.textView.toggleCheckbox = { [weak self] checkbox, generation in
            self?.toggle(checkbox, documentGeneration: generation)
        }
        previewController = controller
        return controller
    }

    private func toggle(_ checkbox: TaskCheckbox, documentGeneration: Int) {
        guard
            let edit = PreviewHit.toggleEdit(
                for: checkbox,
                documentGeneration: documentGeneration,
                currentGeneration: textGeneration,
                body: textView.string
            )
        else {
            NSSound.beep()
            return
        }
        textView.apply(edit)
    }

    private func updateVisibility() {
        let isPreview = mode == .visual
        scrollView.isHidden = !showsNote || isPreview
        previewController?.view.isHidden = !showsNote || !isPreview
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
        let current = treatsStoredRunsAsUnknown ? [] : storedRuns(in: storage)
        let changes = StyleRuns.differences(current: current, target: styling.runs)
        if !changes.isEmpty {
            contentStorage.performEditingTransaction {
                storage.beginEditing()
                for run in changes {
                    storage.setAttributes(theme.attributes(for: run.kinds), range: run.range)
                }
                storage.endEditing()
            }
        }
        textView.typingAttributes = theme.attributes(
            for: StylingApplication.typingKinds(runs: styling.runs, caret: textView.selectedRange().location)
        )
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
        let styling = pipeline.styleNow(textView.string)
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
