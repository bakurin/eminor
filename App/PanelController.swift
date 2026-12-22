import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class PanelController: PanelControlling {
    private let session: EditorSession
    private let panel: NotesPanel
    private let editor: EditorViewController
    private let content: PanelContentViewController
    private let overlays: PanelOverlays
    private let actionMenu = ActionMenuController()
    private let searchItem = SwitcherSearchItem()
    private let shareItem = ShareToolbarItem()
    private let toolbar: PanelToolbar
    private let exporter = NoteExporter()
    private lazy var exportCoordinator = NoteExportCoordinator(
        window: panel,
        exporter: exporter,
        notesRoot: { [weak self] in self?.notesDirectory }
    )
    private var hidesOnDeactivate = false
    private var showsFormatBar = UserSettings.defaultShowsFormatBar
    private var inactiveOpacity = 100
    private var appliedEditorStyle: EditorStyle?
    private var observers: [any NSObjectProtocol] = []
    private var workspaceObserver: (any NSObjectProtocol)?

    var notesDirectory: URL?

    private struct EditorStyle: Equatable {
        let textFont: TextFont
        let codeFont: CodeFont
        let size: Int
    }

    private static let fadeDuration: TimeInterval = 0.15
    private static let maximumTitleLength = 200

    private var switcher: SwitcherModel { overlays.switcher }

    init(session: EditorSession, overlays: PanelOverlays) {
        self.session = session
        self.overlays = overlays
        editor = EditorViewController(session: session)
        content = PanelContentViewController(session: session, overlays: overlays, editor: editor)
        toolbar = PanelToolbar(items: [
            shareItem.item, actionMenu.item, searchItem.magnifierItem, searchItem.searchItem,
        ])
        panel = NotesPanel(content: content, toolbar: toolbar.toolbar)
        panel.title = Self.windowTitle(session.panelTitle)
        searchItem.onOpen = { [weak self, overlays] in
            Task {
                await overlays.showSwitcher()
                // The panel does not activate the app, so a click on a panel that is not key must also make it key
                // for the field to receive typing
                if self?.panel.isKeyWindow == false {
                    self?.restoreKeyIfVisible()
                }
            }
        }
        shareItem.text = { [weak self] in self?.noteText }
        searchItem.onQueryChange = { [weak self] text in self?.queryFieldChanged(text) }
        content.focusSearchField = { [weak self] in self?.searchItem.focus() }
        content.isSearchFieldFocused = { [weak self] in self?.searchItem.isFocused ?? false }
        actionMenu.entries = { [weak self] in self?.actionMenuEntries() ?? [] }
        actionMenu.onClose = { [weak self] chosen in self?.actionMenuClosed(chosen) }
        panel.onShowActionMenu = { [weak self] in self?.showActionMenuUnlessEditingTags() }
        panel.onAction = { [weak self] action in self?.perform(action) }
        panel.onEditTags = { [weak self] in self?.editTags() ?? false }
        panel.onCreateFromQuery = { [weak self] in self?.createNoteFromQuery() ?? false }
        panel.isOverlayPresented = { [weak self] in self?.overlays.isAnyPresented ?? false }
        panel.onClose = { [weak self] in self?.hide() }
        panel.onOverlayKey = { [weak self] key in self?.handleOverlayKey(key) ?? false }
        editor.requestHide = { [weak self] in self?.hide() }
        editor.formatBarMenuClosed = { [weak self] in self?.formatBarMenuClosed() }
        let center = NotificationCenter.default
        // Both notifications are posted on the main queue, so the main actor isolation assumed below holds
        observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.panelBecameKey() }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.panelResignedKey() }
            },
            center.addObserver(forName: NSWindow.didEndSheetNotification, object: panel, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.updateOpacity() }
            },
        ]
        // The task ends with the app: the controller and the session live as long as the panel
        Task { [weak self] in
            for await title in Observations({ session.panelTitle }) {
                let text = Self.windowTitle(title)
                if let panel = self?.panel, panel.title != text {
                    panel.title = text
                }
            }
        }
        startObservingSwitcher()
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateOpacity() }
        }
    }

    isolated deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    var onRevealNote: (@MainActor (NotePath) -> Void)? {
        get { editor.revealNote }
        set { editor.revealNote = newValue }
    }

    var onOpenSettings: (@MainActor () -> Void)?
    var onToggleFormatBar: (@MainActor () -> Void)?
    var canChangeSettings: (@MainActor () -> Bool)?

    func restoreKeyIfVisible() {
        if panel.isVisible {
            bringToFront()
        }
    }

    var onChooseNotesFolder: (@MainActor () -> Void)? {
        get { editor.chooseNotesFolder }
        set { editor.chooseNotesFolder = newValue }
    }

    func setFolderChoiceAvailable(_ isAvailable: Bool) {
        editor.canChooseNotesFolder = isAvailable
    }

    func showFolderNotice(_ message: String?) {
        editor.showFolderNotice(message)
    }

    var isVisible: Bool {
        panel.isVisible
    }

    var isKey: Bool {
        panel.isKeyWindow
    }

    var isActionMenuOpen: Bool {
        actionMenu.isOpen
    }

    func configure(_ settings: PanelSettings) {
        // Restyling re-parses the whole note, so it runs only when the font or size really changed
        let style = EditorStyle(textFont: settings.textFont, codeFont: settings.codeFont, size: settings.fontSize)
        if appliedEditorStyle != style {
            editor.configure(textFont: style.textFont, codeFont: style.codeFont, size: style.size)
            appliedEditorStyle = style
        }
        editor.setHidesScrollBars(settings.hidesScrollBars)
        showsFormatBar = settings.showsFormatBar
        editor.setShowsFormatBar(settings.showsFormatBar)
        content.setHidesScrollBars(settings.hidesScrollBars)
        panel.isFloatingPanel = settings.isAlwaysOnTop
        hidesOnDeactivate = settings.hidesOnDeactivate
        inactiveOpacity = settings.inactiveOpacity
        updateOpacity()
        switch settings.appearance {
        case .system:
            panel.appearance = nil
        case .light:
            panel.appearance = NSAppearance(named: .aqua)
        case .dark:
            panel.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func show() {
        // A panel hidden while dimmed must not fade in; the zero duration also replaces a fade-out still running
        setAlpha(1, duration: 0)
        if panel.isKeyWindow {
            Task { await session.panelDidShow() }
        } else {
            bringToFront()
            updateOpacity()
        }
        if overlays.isAnyPresented, content.isOverlayFocused {
            return
        }
        content.focus()
    }

    func hide() {
        editor.dismissTransientUI()
        actionMenu.cancelTracking()
        overlays.dismissAll()
        endAttachedSheets()
        panel.orderOut(nil)
        Task { await session.saveNow() }
    }

    // MARK: Private helpers

    // A sheet outlives its window's ordering out and would come back with the panel, so each one, the innermost first,
    // ends as cancelled
    private func endAttachedSheets() {
        var sheets: [NSWindow] = []
        var window: NSWindow = panel
        while let sheet = window.attachedSheet {
            sheets.append(sheet)
            window = sheet
        }
        for sheet in sheets.reversed() {
            sheet.sheetParent?.endSheet(sheet, returnCode: .cancel)
        }
    }

    private func bringToFront() {
        // An inactive app's normal-level window would otherwise be ordered behind the active app's windows
        if !panel.isFloatingPanel {
            panel.orderFrontRegardless()
        }
        panel.makeKeyAndOrderFront(nil)
    }

    private func moveThroughHistory(_ direction: NoteHistory.Direction) {
        Task { [overlays] in
            if await overlays.move(direction) == .nothingToOpen {
                NSSound.beep()
            }
        }
    }

    private func perform(_ action: PanelAction) {
        switch action {
        case .newNote:
            createNote()
        case .openNote:
            Task { [overlays] in await overlays.toggleSwitcher() }
        case .noteInfo:
            Task { [overlays] in await overlays.toggleNoteInfo() }
        case .showInFinder:
            if let path = overlays.revealablePath {
                editor.revealNote?(path)
            }
        case .toggleMarkdownMode:
            overlays.toggleMarkdownMode()
        case .copyAsMarkdown:
            if canExportNote, !overlays.isAnyPresented {
                editor.copyAsMarkdown()
            }
        case .format(let command):
            if hasNote, !overlays.isAnyPresented {
                editor.perform(command)
            }
        case .back:
            moveThroughHistory(.back)
        case .forward:
            moveThroughHistory(.forward)
        case .togglePin:
            togglePin()
        case .moveToTrash:
            moveToTrash()
        case .openSettings:
            onOpenSettings?()
        case .toggleFormatBar:
            onToggleFormatBar?()
        case .hidePanel:
            hide()
        case .exportMarkdown:
            if let text = noteText {
                exportCoordinator.exportMarkdown(text: text, notePath: session.shownNotePath)
            }
        case .exportPDF:
            if let text = noteText {
                exportCoordinator.exportPDF(text: text, notePath: session.shownNotePath, theme: editor.previewTheme)
            }
        }
    }

    private func showActionMenuUnlessEditingTags() {
        // The tag field edits text, and the menu would take the keyboard away from it
        guard switcher.tagField == nil else {
            return
        }
        showActionMenu()
    }

    private var hasNote: Bool {
        if case .note = session.content {
            return true
        }
        return false
    }

    private var noteText: String? {
        if case .note(let text, _) = session.content {
            return text
        }
        return nil
    }

    private var canExport: Bool {
        noteText.map(NoteExport.isExportable) ?? false
    }

    private var canExportNote: Bool {
        ActionMenu.canExportNote(hasFolder: session.content != .noFolder, hasNote: hasNote, canExport: canExport)
    }

    private func showActionMenu() {
        actionMenu.popUpBelowToolbar(in: content.view)
    }

    private func actionMenuEntries() -> [ActionMenu.Entry] {
        ActionMenu.entries(
            hasFolder: session.content != .noFolder,
            hasNote: hasNote,
            canTrash: overlays.canTrash,
            canTogglePin: overlays.canTogglePin,
            isPinned: overlays.isTargetPinned,
            canExport: canExport,
            canShowInFinder: overlays.revealablePath != nil,
            isSwitcherPresented: switcher.isPresented,
            isNoteInfoPresented: overlays.noteInfo.isPresented,
            isMarkdownMode: session.mode == .markdown,
            history: session.historyAvailability,
            formatState: hasNote ? editor.formatState() : nil,
            showsFormatBar: showsFormatBar,
            canChangeSettings: canChangeSettings?() ?? false
        )
    }

    // Dismissing a menu without a choice must also return typing to where it was. Returns whether the panel is still
    // visible, which is when the caller goes on to move the focus
    private func restoreKeyAfterMenuClosed() -> Bool {
        updateOpacity()
        guard panel.isVisible else {
            return false
        }
        if !panel.isKeyWindow {
            restoreKeyIfVisible()
        }
        return true
    }

    private func formatBarMenuClosed() {
        if restoreKeyAfterMenuClosed() {
            content.focus()
        }
    }

    private var isAnyMenuOpen: Bool {
        isActionMenuOpen || editor.isFormatBarMenuOpen
    }

    private func actionMenuClosed(_ chosen: PanelAction?) {
        guard restoreKeyAfterMenuClosed() else {
            return
        }
        if let chosen {
            perform(chosen)
            switch chosen {
            case .format, .toggleFormatBar:
                content.focus()
            default:
                break
            }
        } else {
            content.focus()
        }
    }

    // One observer owns the order for every presentation change: the field's text, its width, the title, then focus
    private func startObservingSwitcher() {
        let switcher = switcher
        let session = session
        // The tasks end with the app: the controller and the session live as long as the panel
        Task { [weak self] in
            for await isPresented in Observations({ switcher.isPresented }) {
                self?.switcherPresentationChanged(isPresented)
            }
        }
        Task { [weak self] in
            for await _ in Observations({ switcher.query }) {
                self?.searchItem.setText(switcher.query)
            }
        }
        Task { [weak self] in
            for await isEditingTags in Observations({ switcher.tagField != nil }) {
                self?.searchItem.setAllowsFocus(!isEditingTags)
                if switcher.isPresented {
                    self?.content.focus()
                }
            }
        }
        Task { [weak self] in
            for await hasFolder in Observations({ session.content != .noFolder }) {
                self?.searchItem.setEnabled(hasFolder)
            }
        }
        Task { [weak self] in
            for await _ in Observations({ session.content }) {
                self?.shareItem.setEnabled(self?.canExport ?? false)
            }
        }
    }

    private func switcherPresentationChanged(_ isPresented: Bool) {
        searchItem.setText(isPresented ? switcher.query : "")
        searchItem.setExpanded(isPresented)
        panel.titleVisibility = isPresented ? .hidden : .visible
        content.focus()
    }

    // Typing and the clear button both reach the model at once, so keys the panel takes before the field editor never
    // act on a stale query
    private func queryFieldChanged(_ text: String) {
        guard switcher.isPresented, switcher.tagField == nil else {
            return
        }
        if text != switcher.query {
            switcher.setQuery(text)
        }
        // The clear button may take the keyboard along; the switcher stays open, and focus() is idempotent
        content.focus()
    }

    private func handleOverlayKey(_ key: NotesPanel.OverlayKey) -> Bool {
        guard overlays.isAnyPresented else {
            return false
        }
        switch key {
        case .escape:
            return overlays.handleEscape()
        case .up where switcher.isPresented:
            switcher.moveSelection(by: -1)
        case .down where switcher.isPresented:
            switcher.moveSelection(by: 1)
        case .enter where switcher.isPresented:
            if switcher.tagField == nil {
                openSelectedNote()
            } else {
                Task { [switcher] in await switcher.commitTagEdit() }
            }
        default:
            return false
        }
        return true
    }

    private func openSelectedNote() {
        Task { [switcher] in
            if !(await switcher.openSelected()) {
                NSSound.beep()
            }
        }
    }

    private func editTags() -> Bool {
        guard switcher.isPresented else {
            return false
        }
        content.focusSwitcherList()
        switcher.beginTagEdit()
        return true
    }

    private func createNoteFromQuery() -> Bool {
        guard switcher.isPresented else {
            return false
        }
        Task { [switcher] in
            if !(await switcher.createFromQuery()) {
                NSSound.beep()
            }
        }
        return true
    }

    private func togglePin() {
        Task { [overlays] in
            if !(await overlays.togglePin()) {
                NSSound.beep()
            }
        }
    }

    private func moveToTrash() {
        Task { [overlays] in
            if !(await overlays.moveToTrash()) {
                NSSound.beep()
            }
        }
    }

    private func createNote() {
        // A new note that is already shown does not change the shown note, so the switcher is closed here
        overlays.dismissAll()
        Task { [session] in
            do {
                try await session.newNote()
            } catch {
                // The editor shows the banner that explains why the open note was not left
            }
        }
    }

    private func updateOpacity() {
        let alpha = PanelOpacity.alphaValue(
            isKey: panel.isKeyWindow || isAnyMenuOpen || panel.attachedSheet != nil,
            inactiveOpacity: inactiveOpacity,
            reducesTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        )
        let shouldAnimate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        setAlpha(alpha, duration: shouldAnimate ? Self.fadeDuration : 0)
    }

    private func setAlpha(_ alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = alpha
        }
    }

    private func panelBecameKey() {
        updateOpacity()
        Task { await session.panelDidShow() }
    }

    private func panelResignedKey() {
        updateOpacity()
        guard hidesOnDeactivate, !isAnyMenuOpen else {
            return
        }
        // The new key window is known only after the resignation finished; the app's own windows and sheets, such as
        // the folder picker, keep the panel open
        Task { @MainActor in
            if panel.isVisible, !isAnyMenuOpen, panel.attachedSheet == nil, NSApp.keyWindow == nil {
                hide()
            }
        }
    }

    private static func windowTitle(_ title: EditorSession.PanelTitle) -> String {
        String(title.text.prefix(maximumTitleLength))
    }
}
