import AppKit
import EMinorAppCore
import EMinorCore
import EMinorCoreApple
import Foundation
import Observation
import os

@MainActor
@Observable
final class AppController {
    var isStatusItemInserted = false
    private(set) var hasNotesFolder = false

    let menuModel: MenuModel
    let switcherModel: SwitcherModel

    @ObservationIgnored private let session: EditorSession
    @ObservationIgnored private let panel: PanelController
    @ObservationIgnored private let overlays: PanelOverlays
    @ObservationIgnored private let handler: AppControlHandler
    @ObservationIgnored private let homeDirectory: URL
    @ObservationIgnored private let version: String
    @ObservationIgnored private var isInstallingAgentSkill = false
    @ObservationIgnored private var isTogglingFormatBar = false
    @ObservationIgnored private var notesDirectory: URL? {
        didSet { panel.notesDirectory = notesDirectory }
    }
    @ObservationIgnored private var settingsController: SettingsController?
    @ObservationIgnored private var settingsWindow: SettingsWindowController?
    @ObservationIgnored private var aboutPanel: AboutPanelController?
    @ObservationIgnored private var configWatcher: ConfigWatcher?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var server: ControlServer?
    @ObservationIgnored private var hotKey: GlobalHotKey?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    private static let controlLogger = Logger(subsystem: "app.eminor.EMinor", category: "control")
    private static let settingsLogger = Logger(subsystem: "app.eminor.EMinor", category: "settings")
    private static let storeLogger = Logger(subsystem: "app.eminor.EMinor", category: "store")

    init() {
        homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        let session = EditorSession(clock: ContinuousClock(), uiState: UserDefaultsUIState())
        let switcherModel = SwitcherModel(session: session)
        let overlays = PanelOverlays(
            session: session,
            switcher: switcherModel,
            noteInfo: NoteInfoModel(session: session)
        )
        let panel = PanelController(session: session, overlays: overlays)
        self.overlays = overlays
        self.session = session
        session.onWatchFailure = { error in
            Self.storeLogger.error("applying folder changes failed: \(String(describing: error), privacy: .private)")
        }
        session.onConflictVersionFailure = { error in
            Self.storeLogger.error("keeping conflict versions failed: \(String(describing: error), privacy: .private)")
        }
        self.panel = panel
        self.switcherModel = switcherModel
        menuModel = MenuModel(session: session)
        version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        handler = AppControlHandler(session: session, panel: panel, version: version)
        panel.onRevealNote = { [weak self] path in self?.revealNote(path) }
        panel.onOpenSettings = { [weak self] in self?.showSettings() }
        panel.onToggleFormatBar = { [weak self] in self?.toggleFormatBar() }
        panel.canChangeSettings = { [weak self] in self?.settingsController?.access == .editable }
        panel.onChooseNotesFolder = { [weak self] in
            Task { await self?.chooseNotesFolder(createSuggestion: false) }
        }
        hotKey = GlobalHotKey(
            onPress: { [weak self] in self?.togglePanel() },
            onProblem: { [menuModel] problem in menuModel.setHotKeyProblem(problem) }
        )
        settingsController = SettingsController(
            configStore: ConfigStore(homeDirectory: homeDirectory),
            homeDirectory: homeDirectory,
            clock: ContinuousClock(),
            applier: self,
            menuModel: menuModel,
            session: session
        )
    }

    // MARK: Launch

    func start() async {
        guard await startControlServer() else {
            NSApp.terminate(nil)
            return
        }
        isStatusItemInserted = true
        startMenuRefresh()
        await applySettings()
    }

    // MARK: Menu actions

    func showNotes() {
        panel.show()
    }

    func showConflicts() {
        panel.show()
        Task { [overlays] in
            await overlays.showConflicts()
        }
    }

    func togglePanel() {
        switch PanelToggle.action(
            isVisible: panel.isVisible,
            isKey: panel.isKey,
            isActionMenuOpen: panel.isActionMenuOpen
        ) {
        case .show, .focus:
            panel.show()
        case .hide:
            panel.hide()
        }
    }

    func newNote() {
        overlays.dismissAll()
        Task {
            do {
                try await session.newNote()
            } catch {
                // The panel shows the banner that explains why the open note was not left
            }
            panel.show()
        }
    }

    func openNote(_ path: NotePath) {
        Task {
            do {
                try await session.open(path)
            } catch {
                // The panel shows the banner that explains why the open note was not left
            }
            panel.show()
        }
    }

    func openNotesFolderInFinder() {
        if let notesDirectory {
            NSWorkspace.shared.open(notesDirectory)
        }
    }

    func showSettings() {
        if settingsWindow == nil, let settingsController {
            let home = homeDirectory
            settingsWindow = SettingsWindowController(
                controller: settingsController,
                notesFolderSuggestion: { NotesFolderSetup.suggestedFolder(homeDirectory: home) },
                restorePanelFocus: { [panel] in panel.restoreKeyIfVisible() }
            )
        }
        settingsWindow?.show()
    }

    func toggleFormatBar() {
        guard let settingsController, settingsController.access == .editable else {
            NSSound.beep()
            return
        }
        // A second toggle before the first write lands would read the old value and write it again
        guard !isTogglingFormatBar else {
            return
        }
        isTogglingFormatBar = true
        let showsFormatBar = !settingsController.settings.showsFormatBar
        Task {
            defer { isTogglingFormatBar = false }
            do {
                try await settingsController.setShowsFormatBar(showsFormatBar)
            } catch {
                NSSound.beep()
                let reason = String(describing: error)
                Self.settingsLogger.error("format bar setting was not saved: \(reason, privacy: .private)")
            }
        }
    }

    func showAbout() {
        guard let settingsController else {
            return
        }
        if aboutPanel == nil {
            aboutPanel = AboutPanelController(restorePanelFocus: { [panel] in panel.restoreKeyIfVisible() })
        }
        aboutPanel?.show(isAlwaysOnTop: settingsController.settings.isAlwaysOnTop)
    }

    func openDocumentation() {
        if let repository = URL.repository {
            NSWorkspace.shared.open(repository)
        }
    }

    func installCommandLineTool() {
        NSApp.activate()
        let installation = CommandLineToolInstallation(bundleURL: Bundle.main.bundleURL, homeDirectory: homeDirectory)
        Task {
            do throws(CommandLineToolInstallError) {
                let result = try await installation.run { @MainActor occupant in
                    Self.confirmReplacing(occupant)
                }
                if let result {
                    Self.showInstallResult(result)
                }
            } catch {
                Self.showInstallFailure(error)
            }
        }
    }

    func installAgentSkill() {
        guard !isInstallingAgentSkill else {
            return
        }
        isInstallingAgentSkill = true
        NSApp.activate()
        let installation = AgentSkillInstallation(
            bundleURL: Bundle.main.bundleURL,
            homeDirectory: homeDirectory,
            codexHomeEnvironmentValue: ProcessInfo.processInfo.environment["CODEX_HOME"],
            version: version
        )
        Task {
            defer { isInstallingAgentSkill = false }
            do throws(AgentSkillInstallError) {
                let report = try await installation.run()
                Self.showAgentSkillReport(report, homeDirectory: homeDirectory)
            } catch {
                Self.showAgentSkillFailure(error)
            }
        }
    }

    func revealNote(_ path: NotePath) {
        guard let notesDirectory else {
            return
        }
        let url = notesDirectory.appending(path: path.description, directoryHint: .notDirectory)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func quit() {
        NSApp.terminate(nil)
    }

    func prepareToTerminate() async -> Bool {
        refreshTask?.cancel()
        noticeTask?.cancel()
        settingsController?.stop()
        if await session.prepareToQuit() {
            await stopControlServer()
            return true
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Your note could not be saved")
        alert.informativeText = String(
            localized: "Quitting now would lose the text you typed. Cancel to keep E Minor open and try again."
        )
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Quit without saving"))
        guard alert.runModal() == .alertSecondButtonReturn else {
            startMenuRefresh()
            return false
        }
        await stopControlServer()
        return true
    }

    // MARK: Private helpers

    private static func confirmReplacing(_ occupant: CommandLineToolOccupant) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(
            localized: "Replace the existing eminor at \(CommandLineToolInstallation.displayLinkFolder)?"
        )
        alert.informativeText = occupant.replacementText
        alert.addButton(withTitle: String(localized: "Replace"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func showInstallResult(_ result: CommandLineToolInstallResult) {
        let alert = NSAlert()
        switch result {
        case .linked:
            alert.messageText = String(localized: "The command-line tool is installed")
            alert.informativeText = String(
                localized: """
                    eminor is linked at \(CommandLineToolInstallation.displayLinkPath). If the command is not found, add the folder to PATH:

                    zsh: echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
                    fish: fish_add_path \(CommandLineToolInstallation.displayLinkFolder)
                    """
            )
        case .alreadyInstalled:
            alert.messageText = String(localized: "The command-line tool is already installed")
            alert.informativeText = String(
                localized: "\(CommandLineToolInstallation.displayLinkPath) already points to this copy of E Minor."
            )
        }
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private static func showInstallFailure(_ error: CommandLineToolInstallError) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "The command-line tool was not installed")
        alert.informativeText = error.text
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private static func showAgentSkillReport(_ report: AgentSkillInstallReport, homeDirectory: URL) {
        let alert = NSAlert()
        alert.alertStyle = report.needsAttention ? .warning : .informational
        alert.messageText =
            report.installed.isEmpty
            ? String(localized: "The agent skill was not installed")
            : String(localized: "The agent skill is installed")
        var lines: [String] = []
        for target in report.installed {
            lines.append(
                String(
                    localized:
                        "\(target.agent.displayName): \(target.displayPath(homeDirectory: homeDirectory))"
                )
            )
        }
        for skip in report.skipped {
            lines.append(
                String(
                    localized:
                        "\(skip.target.agent.displayName) (\(skip.target.displayPath(homeDirectory: homeDirectory))): \(skip.reason.text)"
                )
            )
        }
        lines.append("")
        lines.append(String(localized: "Restart running agent sessions to pick up the skill."))
        lines.append(String(localized: "Reinstall after updating E Minor to refresh the skill."))
        lines.append(
            String(
                localized:
                    "The skill uses the eminor command; install it with Tools ▸ Install Command-Line Tool… if you haven't."
            )
        )
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private static func showAgentSkillFailure(_ error: AgentSkillInstallError) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "The agent skill was not installed")
        alert.informativeText = error.text
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private func startControlServer() async -> Bool {
        let socketURL = homeDirectory.appending(
            path: "Library/Application Support/EMinor/eminor.sock",
            directoryHint: .notDirectory
        )
        let newServer = ControlServer(socketURL: socketURL, handler: handler)
        do {
            try await newServer.start()
            server = newServer
        } catch .anotherInstanceRunning {
            return false
        } catch {
            Self.controlLogger.error("control server did not start: \(String(describing: error), privacy: .private)")
            menuModel.setControlServerError(error)
        }
        return true
    }

    private func stopControlServer() async {
        await server?.stop()
        server = nil
    }

    private func startMenuRefresh() {
        refreshTask?.cancel()
        let model = menuModel
        refreshTask = Task {
            for await _ in Observations({ model.indexRevision }) {
                await model.refresh()
            }
        }
    }

    private func applySettings() async {
        guard let settingsController else {
            return
        }
        startFolderNoticeObservation(settingsController)
        let configStore = ConfigStore(homeDirectory: homeDirectory)
        let watcher = ConfigWatcher(fileURL: configStore.fileURL, homeDirectory: homeDirectory)
        configWatcher = watcher
        await settingsController.start(changes: watcher.changes())
        if settingsController.access == .editable, settingsController.settings.notesDirectory == nil {
            await chooseNotesFolder(createSuggestion: true)
        }
    }

    private func startFolderNoticeObservation(_ controller: SettingsController) {
        noticeTask?.cancel()
        noticeTask = Task { [panel] in
            for await notice in Observations({ controller.folderNotice }) {
                panel.showFolderNotice(notice?.text)
            }
        }
    }

    private func chooseNotesFolder(createSuggestion: Bool) async {
        guard let settingsController, settingsController.access == .editable else {
            return
        }
        NSApp.activate()
        let suggestion: URL
        if createSuggestion {
            do {
                suggestion = try NotesFolderSetup.prepareSuggestedFolder(homeDirectory: homeDirectory)
            } catch {
                Self.storeLogger.error("suggested notes folder was not created")
                suggestion = NotesFolderSetup.suggestedFolder(homeDirectory: homeDirectory)
            }
        } else {
            suggestion = NotesFolderSetup.suggestedFolder(homeDirectory: homeDirectory)
        }
        if let folder = NotesFolderPicker.pick(startingAt: suggestion) {
            switch await settingsController.chooseNotesFolder(folder) {
            case .switchedButNotSaved(let error):
                Self.storeLogger.error("notes folder was not saved: \(String(describing: error), privacy: .private)")
            case .switched, .notEditable, .refused, .unusable:
                break
            }
        }
        panel.show()
    }

    private func setNotesDirectory(_ directory: URL?) async -> FolderSwitch {
        let store = directory.map {
            FolderStore(
                root: $0,
                fileAccess: CoordinatedFileAccess(),
                conflictVersions: ICloudConflictVersions(),
                contentAvailability: DatalessContentAvailability(),
                now: { Date.now },
                timeZone: { TimeZone.current },
                random: SystemRandomNumberGenerator()
            )
        }
        let folderKey = directory?.path(percentEncoded: false) ?? ""
        let changes = directory.flatMap { FolderWatcher(root: $0).changes() }
        if directory != nil, changes == nil {
            Self.storeLogger.error("notes folder is not watched, falling back to rescans on switcher open")
        }
        let result = await session.setNotesFolder(store, folderKey: folderKey, changes: changes)
        switch result {
        case .refused:
            break
        case .unusable:
            // Without a previous folder the session shows the placeholder; with one it keeps working in it
            if session.content == .noFolder {
                notesDirectory = nil
                hasNotesFolder = false
                menuModel.setNotesStore(nil)
                switcherModel.setNotesStore(nil)
            }
        case .switched:
            let isUsable = store != nil
            notesDirectory = directory
            hasNotesFolder = isUsable
            menuModel.setNotesStore(store)
            switcherModel.setNotesStore(store)
            if isUsable {
                await menuModel.refresh()
            }
        }
        return result
    }
}

extension AppController: SettingsApplying {
    func applyPanelSettings(_ settings: PanelSettings) {
        session.openNotesIn = settings.openNotesIn
        panel.configure(settings)
        settingsWindow?.setLevel(.panel(isAlwaysOnTop: settings.isAlwaysOnTop))
        aboutPanel?.setLevel(.panel(isAlwaysOnTop: settings.isAlwaysOnTop))
    }

    func registerHotKey(_ shortcut: Shortcut?) -> MenuModel.HotKeyProblem? {
        hotKey?.register(shortcut)
    }

    func switchNotesFolder(to directory: URL?) async -> FolderSwitch {
        await setNotesDirectory(directory)
    }

    func setFolderChoiceAvailable(_ isAvailable: Bool) {
        panel.setFolderChoiceAvailable(isAvailable)
    }
}
