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
    @ObservationIgnored private let handler: AppControlHandler
    @ObservationIgnored private let homeDirectory: URL
    @ObservationIgnored private var notesDirectory: URL?
    @ObservationIgnored private var isConfigUsable = false
    @ObservationIgnored private var server: ControlServer?
    @ObservationIgnored private var hotKey: GlobalHotKey?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    private static let controlLogger = Logger(subsystem: "app.eminor.EMinor", category: "control")
    private static let configLogger = Logger(subsystem: "app.eminor.EMinor", category: "config")
    private static let storeLogger = Logger(subsystem: "app.eminor.EMinor", category: "store")

    init() {
        homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        let session = EditorSession(clock: ContinuousClock(), uiState: UserDefaultsUIState())
        let switcherModel = SwitcherModel(session: session)
        let panel = PanelController(session: session, switcher: switcherModel)
        self.session = session
        self.panel = panel
        self.switcherModel = switcherModel
        menuModel = MenuModel(session: session)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        handler = AppControlHandler(session: session, panel: panel, version: version)
        panel.onRevealNote = { [weak self] path in self?.revealNote(path) }
        panel.onChooseNotesFolder = { [weak self] in
            Task { await self?.chooseNotesFolder(createSuggestion: false) }
        }
        hotKey = GlobalHotKey(
            onPress: { [weak self] in self?.togglePanel() },
            onProblem: { [menuModel] problem in menuModel.setHotKeyProblem(problem) }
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

    func togglePanel() {
        switch PanelToggle.action(isVisible: panel.isVisible, isKey: panel.isKey) {
        case .show, .focus:
            panel.show()
        case .hide:
            panel.hide()
        }
    }

    func newNote() {
        switcherModel.dismiss()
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
        let configStore = ConfigStore(homeDirectory: homeDirectory)
        let settings: UserSettings?
        do {
            settings = UserSettings(file: try configStore.load() ?? ConfigFile(), homeDirectory: homeDirectory)
        } catch {
            Self.configLogger.error("config file not usable: \(String(describing: error), privacy: .private)")
            settings = nil
        }
        menuModel.setSettings(settings)
        isConfigUsable = settings != nil
        panel.setFolderChoiceAvailable(isConfigUsable)
        panel.configure(
            hidesOnDeactivate: settings?.hidesOnDeactivate ?? false,
            appearance: settings?.appearance ?? .system,
            editorFont: settings?.editorFont ?? .monospaced,
            fontSize: (settings ?? UserSettings(file: ConfigFile(), homeDirectory: homeDirectory)).fontSize
        )
        hotKey?.register(settings?.hotkey)
        _ = await setNotesDirectory(settings?.notesDirectory)
        if let settings, settings.notesDirectory == nil {
            await chooseNotesFolder(createSuggestion: true)
        }
    }

    private func chooseNotesFolder(createSuggestion: Bool) async {
        guard isConfigUsable else {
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
        if let folder = NotesFolderPicker.pick(startingAt: suggestion), await setNotesDirectory(folder) {
            do {
                try NotesFolderSetup.choose(
                    folder,
                    configStore: ConfigStore(homeDirectory: homeDirectory),
                    homeDirectory: homeDirectory
                )
            } catch {
                Self.storeLogger.error("notes folder was not saved: \(String(describing: error), privacy: .private)")
            }
        }
        panel.show()
    }

    // Returns false when the folder was not switched: the open note could not be saved or the folder cannot be scanned
    private func setNotesDirectory(_ directory: URL?) async -> Bool {
        let store = directory.map {
            FolderStore(
                root: $0,
                fileAccess: CoordinatedFileAccess(),
                now: { Date.now },
                timeZone: { TimeZone.current },
                random: SystemRandomNumberGenerator()
            )
        }
        let folderKey = directory?.path(percentEncoded: false) ?? ""
        switch await session.setNotesFolder(store, folderKey: folderKey) {
        case .refused:
            return false
        case .unusable:
            // Without a previous folder the session shows the placeholder; with one it keeps working in it
            if session.content == .noFolder {
                notesDirectory = nil
                hasNotesFolder = false
                menuModel.setNotesStore(nil)
                switcherModel.setNotesStore(nil)
            }
            return false
        case .switched:
            let isUsable = store != nil
            notesDirectory = directory
            hasNotesFolder = isUsable
            menuModel.setNotesStore(store)
            switcherModel.setNotesStore(store)
            if isUsable {
                await menuModel.refresh()
            }
            return true
        }
    }
}
