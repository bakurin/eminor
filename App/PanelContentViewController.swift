import AppKit
import EMinorAppCore
import EMinorCore
import SwiftUI

@MainActor
final class PanelContentViewController: NSViewController {
    let editor: EditorViewController
    private let session: EditorSession
    private let switcher: SwitcherModel
    private let hostingView: NSHostingView<SwitcherView>
    private let switcherFocus: SwitcherFocus

    init(session: EditorSession, switcher: SwitcherModel, editor: EditorViewController) {
        self.session = session
        self.switcher = switcher
        self.editor = editor
        let focus = SwitcherFocus()
        switcherFocus = focus
        hostingView = NSHostingView(
            rootView: SwitcherView(model: switcher, focus: focus, hidesScrollBars: UserSettings.defaultHidesScrollBars)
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
        hostingView.rootView = SwitcherView(model: switcher, focus: switcherFocus, hidesScrollBars: hidesScrollBars)
    }

    func focus() {
        if switcher.isPresented {
            view.window?.makeFirstResponder(hostingView)
            switcherFocus.requestSearchField()
        } else if let target = editor.focusTarget {
            view.window?.makeFirstResponder(target)
        }
    }

    var isSwitcherFocused: Bool {
        guard let responder = view.window?.firstResponder as? NSView else {
            return false
        }
        return responder.isDescendant(of: hostingView)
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
        view.addSubview(editor.view)
        view.addSubview(hostingView)
        NSLayoutConstraint.activate([
            editor.view.topAnchor.constraint(equalTo: view.topAnchor),
            editor.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            editor.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editor.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: view.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hostingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        startObserving()
    }

    // MARK: Private helpers

    private func startObserving() {
        let session = session
        let switcher = switcher
        // The tasks end with the app: the controller and the session live as long as the panel
        Task { [weak self] in
            for await isPresented in Observations({ switcher.isPresented }) {
                self?.presentationChanged(isPresented)
            }
        }
        Task {
            for await _ in Observations({ (session.indexRevision, session.shownNoteRevision) }) {
                await switcher.sessionDidChange()
            }
        }
    }

    private func presentationChanged(_ isPresented: Bool) {
        hostingView.isHidden = !isPresented
        focus()
    }
}
