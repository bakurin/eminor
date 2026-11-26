import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorViewController: NSViewController, NSTextViewDelegate {
    private let session: EditorSession
    private let textView = NSTextView(usingTextLayoutManager: true)
    private let scrollView = NSScrollView()
    private let bannerView = BannerView()
    private let placeholderLabel = NSTextField(wrappingLabelWithString: "")
    private let placeholderButton = NSButton()
    private let placeholderStack = NSStackView()
    private var placeholderAction: (@MainActor () -> Void)?
    var revealNote: (@MainActor (NotePath) -> Void)?
    var chooseNotesFolder: (@MainActor () -> Void)?
    var requestHide: (@MainActor () -> Void)?
    var canChooseNotesFolder = false {
        didSet { render() }
    }
    private var appliedRevision = 0
    private var observationTask: Task<Void, Never>?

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
        bannerView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        placeholderStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        view.addSubview(bannerView)
        view.addSubview(placeholderStack)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bannerView.topAnchor.constraint(equalTo: guide.topAnchor),
            bannerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bannerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: bannerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            placeholderStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            placeholderStack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            placeholderStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            placeholderStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
        session.onReload = { [weak self] text, revision, keepsSelection in
            self?.apply(text: text, revision: revision, keepsSelection: keepsSelection)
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

    func configure(font: EditorFont, size: Int) {
        let pointSize = CGFloat(size)
        switch font {
        case .monospaced:
            textView.font = .monospacedSystemFont(ofSize: pointSize, weight: .regular)
        case .proportional:
            textView.font = .systemFont(ofSize: pointSize)
        }
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        session.edit(textView.string, revision: appliedRevision)
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            requestHide?()
            return true
        case #selector(NSResponder.deleteToBeginningOfLine(_:)):
            Task { [session] in
                await session.trashCurrent()
            }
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
        configure(font: .monospaced, size: 14)
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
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
    private func apply(text: String, revision: Int, keepsSelection: Bool) {
        let selection = keepsSelection ? textView.selectedRange() : NSRange(location: 0, length: 0)
        textView.string = text
        let length = (text as NSString).length
        let location = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        textView.undoManager?.removeAllActions()
        appliedRevision = revision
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
            bannerView.isHidden = true
            return
        }
        bannerView.isHidden = false
        switch banner {
        case .saveFailed:
            bannerView.show(
                message: String(localized: "The note could not be saved. It will be tried again on the next edit."),
                buttonTitle: nil,
                action: nil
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
                message: String(localized: "The note could not be saved, so it stays open."),
                buttonTitle: nil,
                action: nil
            )
        }
    }

    @objc private func placeholderButtonPressed() {
        placeholderAction?()
    }
}
