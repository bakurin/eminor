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
    // Separate from the window's, which the switcher's fields use, so undo in a field never reaches the hidden note
    private let editorUndoManager = UndoManager()
    private var theme = EditorTheme(font: .monospaced, size: UserSettings.defaultFontSize)
    private var textGeneration = 0
    private var latestStyling: (styling: MarkdownStyling, generation: Int)?
    private var appliedRevision = 0
    private var observationTask: Task<Void, Never>?
    var revealNote: (@MainActor (NotePath) -> Void)?
    var chooseNotesFolder: (@MainActor () -> Void)?
    var requestHide: (@MainActor () -> Void)?
    var requestTrash: (@MainActor () -> Void)?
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
        scrollView.isHidden ? nil : textView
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
        }
        textView.stylingForClick = { [weak self] in self?.stylingMatchingText() }
        textView.openLink = { [weak self] link in self?.open(link) }
        session.onReload = { [weak self] reload in
            self?.apply(reload)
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
        guard scrollView.hasVerticalScroller == hidesScrollBars else {
            return
        }
        scrollView.hasVerticalScroller = !hidesScrollBars
    }

    func configure(font: EditorFont, size: Int) {
        theme = EditorTheme(font: font, size: size)
        resetTypingAttributes()
        guard let storage = textView.textContentStorage?.textStorage, storage.length > 0 else {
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
        pipeline.request(text, generation: textGeneration)
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        editorUndoManager
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            requestHide?()
            return true
        case #selector(NSResponder.deleteToBeginningOfLine(_:)):
            requestTrash?()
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
        textView.textContainerInset = NSSize(width: 12, height: 8)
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
        let selection: NSRange
        switch reload.selection {
        case .keep:
            selection = textView.selectedRange()
        case .start:
            selection = NSRange(location: 0, length: 0)
        case .end:
            selection = NSRange(location: (text as NSString).length, length: 0)
        }
        textGeneration += 1
        resetTypingAttributes()
        textView.string = text
        let length = (text as NSString).length
        let location = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        textView.undoManager?.removeAllActions()
        appliedRevision = reload.revision
        applyStyling(pipeline.styleNow(text), generation: textGeneration)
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
        case .note:
            placeholderStack.isHidden = true
            scrollView.isHidden = false
        }
    }

    private func showPlaceholder(
        _ message: String,
        buttonTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        scrollView.isHidden = true
        placeholderStack.isHidden = false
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
            bannerView.show(
                message: String(localized: "The note could not be saved. It will be tried again on the next edit.")
            )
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
