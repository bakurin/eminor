import AppKit
import EMinorAppCore
import EMinorCore
import SwiftUI

@MainActor
final class PanelContentViewController: NSViewController {
    let editor: EditorViewController

    // The search field lives in the panel's toolbar; the owner of the toolbar supplies these
    var focusSearchField: (() -> Void)?
    var isSearchFieldFocused: (() -> Bool)?

    private let session: EditorSession
    private let overlays: PanelOverlays
    private let hostingView: NSHostingView<SwitcherView>
    private let noteInfoHostingView: NSHostingView<NoteInfoView>

    private var switcher: SwitcherModel { overlays.switcher }
    private var noteInfo: NoteInfoModel { overlays.noteInfo }

    init(session: EditorSession, overlays: PanelOverlays, editor: EditorViewController) {
        self.session = session
        self.overlays = overlays
        self.editor = editor
        hostingView = NSHostingView(
            rootView: SwitcherView(
                model: overlays.switcher,
                hidesScrollBars: UserSettings.defaultHidesScrollBars
            )
        )
        noteInfoHostingView = NSHostingView(
            rootView: NoteInfoView(
                model: overlays.noteInfo,
                revealNote: { [weak editor] path in editor?.revealNote?(path) }
            )
        )
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PanelContentViewController is created in code only")
    }

    func setHidesScrollBars(_ hidesScrollBars: Bool) {
        guard hostingView.rootView.hidesScrollBars != hidesScrollBars else {
            return
        }
        hostingView.rootView = SwitcherView(model: switcher, hidesScrollBars: hidesScrollBars)
    }

    func focus() {
        if switcher.isPresented {
            if switcher.tagField == nil {
                focusSearchField?()
            } else {
                focusSwitcherList()
            }
        } else if noteInfo.isPresented {
            // Never the text view, so typing cannot change the note; the window itself takes the keys when the
            // hosting view declines
            if view.window?.makeFirstResponder(noteInfoHostingView) != true {
                view.window?.makeFirstResponder(nil)
            }
        } else if let target = editor.focusTarget {
            view.window?.makeFirstResponder(target)
        }
    }

    /// Makes the switcher's list the first responder, so a SwiftUI field in a row can take focus
    func focusSwitcherList() {
        view.window?.makeFirstResponder(hostingView)
    }

    var isOverlayFocused: Bool {
        if switcher.isPresented, isSearchFieldFocused?() == true {
            return true
        }
        guard let responder = view.window?.firstResponder as? NSView else {
            return false
        }
        return responder.isDescendant(of: hostingView) || responder.isDescendant(of: noteInfoHostingView)
    }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: NotesPanel.defaultSize))
        addChild(editor)
        editor.view.translatesAutoresizingMaskIntoConstraints = false
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        // The overlay fills whatever size the panel has; letting SwiftUI's ideal size constrain it shrinks the panel
        // to the closed switcher's empty view
        hostingView.sizingOptions = []
        hostingView.isHidden = true
        noteInfoHostingView.translatesAutoresizingMaskIntoConstraints = false
        noteInfoHostingView.sizingOptions = []
        noteInfoHostingView.isHidden = true
        view.addSubview(editor.view)
        view.addSubview(hostingView)
        view.addSubview(noteInfoHostingView)
        NSLayoutConstraint.activate([
            editor.view.topAnchor.constraint(equalTo: view.topAnchor),
            editor.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            editor.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editor.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: view.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hostingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            noteInfoHostingView.topAnchor.constraint(equalTo: view.topAnchor),
            noteInfoHostingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            noteInfoHostingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            noteInfoHostingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        startObserving()
    }

    // MARK: Private helpers

    private func startObserving() {
        let session = session
        let switcher = switcher
        let noteInfo = noteInfo
        // The tasks end with the app: the controller and the session live as long as the panel
        Task { [weak self] in
            for await isPresented in Observations({ switcher.isPresented }) {
                self?.hostingView.isHidden = !isPresented
            }
        }
        Task { [weak self] in
            for await isPresented in Observations({ noteInfo.isPresented }) {
                self?.noteInfoHostingView.isHidden = !isPresented
                self?.focus()
            }
        }
        // The switcher rebuilds its rows from the index, so it must not refresh on every edit or banner change like the
        // note info does
        Task {
            for await _ in Observations({ (session.indexRevision, session.shownNoteRevision) }) {
                await switcher.sessionDidChange()
            }
        }
        Task {
            for await _ in Observations({
                (session.indexRevision, session.shownNoteRevision, session.content, session.banner)
            }) {
                await noteInfo.sessionDidChange()
            }
        }
    }
}
