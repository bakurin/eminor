#if os(macOS)
    import Carbon.HIToolbox
    import Dispatch
    import EMinorAppCore
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Observation
    import Synchronization
    import Testing

    // A layout given as a character-to-key-code table, standing in for the user's keyboard
    @MainActor
    struct FakeKeyboardLayout: KeyboardLayout {
        let keyCodes: [Character: UInt32]

        func keyCode(typing character: Character) -> UInt32? {
            keyCodes[character]
        }

        func character(forKeyCode keyCode: UInt32) -> Character? {
            keyCodes.first { $0.value == keyCode }?.key
        }

        static let empty = FakeKeyboardLayout(keyCodes: [:])

        static let qwertz = FakeKeyboardLayout(keyCodes: ["z": UInt32(kVK_ANSI_Y), "y": UInt32(kVK_ANSI_Z)])

        // Letters moved, digits need Shift, `,` on the M key and `m` on the semicolon key
        static let azerty = FakeKeyboardLayout(keyCodes: [
            "a": UInt32(kVK_ANSI_Q), "q": UInt32(kVK_ANSI_A), "z": UInt32(kVK_ANSI_W), "w": UInt32(kVK_ANSI_Z),
            "m": UInt32(kVK_ANSI_Semicolon), ",": UInt32(kVK_ANSI_M),
            "&": UInt32(kVK_ANSI_1), "é": UInt32(kVK_ANSI_2), "\"": UInt32(kVK_ANSI_3), "'": UInt32(kVK_ANSI_4),
            "(": UInt32(kVK_ANSI_5), "§": UInt32(kVK_ANSI_6), "è": UInt32(kVK_ANSI_7), "!": UInt32(kVK_ANSI_8),
            "ç": UInt32(kVK_ANSI_9), "à": UInt32(kVK_ANSI_0),
        ])
    }

    @MainActor
    final class InMemoryUIState: UIStateStoring {
        private var values: [String: String] = [:]

        func lastNote(forFolder folderKey: String) -> String? {
            values[folderKey]
        }

        func setLastNote(_ value: String?, forFolder folderKey: String) {
            values[folderKey] = value
        }
    }

    // Blocks the next coordinated read or write inside its block until released, so a test can act while a store call
    // is in flight. A held call blocks the store's own thread, never one of the shared pool's
    final class GatedFileAccess: FileAccessCoordinating {
        enum Gate {
            case reading
            case writing
        }

        private struct State {
            var holdsNext: Gate?
            var readCount = 0
        }

        private let state = Mutex(State())
        private let gate = DispatchSemaphore(value: 0)
        private let entries: AsyncStream<Void>
        private let entry: AsyncStream<Void>.Continuation

        init() {
            (entries, entry) = AsyncStream.makeStream()
        }

        func holdNext(_ access: Gate) {
            state.withLock { $0.holdsNext = access }
        }

        func waitUntilHeld() async {
            var iterator = entries.makeAsyncIterator()
            _ = await iterator.next()
        }

        func release() {
            gate.signal()
        }

        var readCount: Int {
            state.withLock { $0.readCount }
        }

        func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
            state.withLock { $0.readCount += 1 }
            holdIfGated(.reading)
            return try body(url)
        }

        func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
            holdIfGated(.writing)
            return try body(url)
        }

        func coordinateMoving(
            from source: URL,
            to target: URL,
            _ body: (URL, URL) throws(StoreError) -> Bool
        ) throws(StoreError) -> Bool {
            try body(source, target)
        }

        private func holdIfGated(_ access: Gate) {
            let isHeld = state.withLock { state in
                guard state.holdsNext == access else {
                    return false
                }
                state.holdsNext = nil
                return true
            }
            guard isHeld else {
                return
            }
            entry.yield()
            gate.wait()
        }
    }

    // Stands in for the styler: the next call armed with `holdNext()` blocks until released, so a test can act while a
    // parse is in flight. Unarmed calls run straight through. A held call blocks the pipeline's own thread, never one of
    // the shared pool's
    final class GatedStyler: Sendable {
        private struct State {
            var holdsNext = false
            var styledTexts: [String] = []
        }

        private let state = Mutex(State())
        private let gate = DispatchSemaphore(value: 0)
        private let starts: AsyncStream<Void>
        private let start: AsyncStream<Void>.Continuation
        private let returns: AsyncStream<Void>
        private let returned: AsyncStream<Void>.Continuation

        init() {
            (starts, start) = AsyncStream.makeStream()
            (returns, returned) = AsyncStream.makeStream()
        }

        var styledTexts: [String] {
            state.withLock { $0.styledTexts }
        }

        func holdNext() {
            state.withLock { $0.holdsNext = true }
        }

        func waitUntilHeld() async {
            var iterator = starts.makeAsyncIterator()
            _ = await iterator.next()
        }

        func waitUntilReturned() async {
            var iterator = returns.makeAsyncIterator()
            _ = await iterator.next()
        }

        func release() {
            gate.signal()
        }

        func style(_ text: String) -> MarkdownStyling {
            let isHeld = state.withLock { state in
                state.styledTexts.append(text)
                let isHeld = state.holdsNext
                state.holdsNext = false
                return isHeld
            }
            if isHeld {
                start.yield()
                gate.wait()
            }
            let styling = MarkdownStyler().style(text)
            if isHeld {
                returned.yield()
            }
            return styling
        }
    }

    // Stands in for the preview renderer, with the same hold and release protocol as `GatedStyler`
    final class GatedRenderer: Sendable {
        private struct State {
            var holdsNext = false
            var renderedTexts: [String] = []
        }

        private let state = Mutex(State())
        private let gate = DispatchSemaphore(value: 0)
        private let starts: AsyncStream<Void>
        private let start: AsyncStream<Void>.Continuation
        private let returns: AsyncStream<Void>
        private let returned: AsyncStream<Void>.Continuation

        init() {
            (starts, start) = AsyncStream.makeStream()
            (returns, returned) = AsyncStream.makeStream()
        }

        var renderedTexts: [String] {
            state.withLock { $0.renderedTexts }
        }

        func holdNext() {
            state.withLock { $0.holdsNext = true }
        }

        func waitUntilHeld() async {
            var iterator = starts.makeAsyncIterator()
            _ = await iterator.next()
        }

        func waitUntilReturned() async {
            var iterator = returns.makeAsyncIterator()
            _ = await iterator.next()
        }

        func release() {
            gate.signal()
        }

        func render(_ text: String) -> PreviewDocument {
            let isHeld = state.withLock { state in
                state.renderedTexts.append(text)
                let isHeld = state.holdsNext
                state.holdsNext = false
                return isHeld
            }
            if isHeld {
                start.yield()
                gate.wait()
            }
            let document = PreviewRenderer().render(text)
            if isHeld {
                returned.yield()
            }
            return document
        }
    }

    // Runs an action inside the nth coordinated write at a path, before its body, as another writer would between the
    // store's check and its write
    final class WriteHookFileAccess: FileAccessCoordinating {
        private struct State {
            var writes = 0
            var action: (@Sendable () -> Void)?
            var occurrence = 0
            var path = ""
        }

        private let state = Mutex(State())

        func run(onWrite occurrence: Int, at url: URL, _ action: @escaping @Sendable () -> Void) {
            state.withLock {
                $0 = State(action: action, occurrence: occurrence, path: url.path)
            }
        }

        func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
            try body(url)
        }

        func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
            let action = state.withLock { state -> (@Sendable () -> Void)? in
                guard url.path == state.path else {
                    return nil
                }
                state.writes += 1
                return state.writes == state.occurrence ? state.action : nil
            }
            action?()
            return try body(url)
        }

        func coordinateMoving(
            from source: URL,
            to target: URL,
            _ body: (URL, URL) throws(StoreError) -> Bool
        ) throws(StoreError) -> Bool {
            try body(source, target)
        }
    }

    @MainActor
    final class FakePanel: PanelControlling {
        var isVisible = false
        private(set) var shows = 0
        private(set) var hides = 0

        func show() {
            isVisible = true
            shows += 1
        }

        func hide() {
            isVisible = false
            hides += 1
        }
    }

    // Records every call of the settings controller and answers from a script
    @MainActor
    final class FakeSettingsApplier: SettingsApplying {
        enum Call: Equatable {
            case panel(PanelSettings)
            case hotkey(Shortcut?)
            case folder(URL?)
            case folderChoice(Bool)
        }

        private(set) var calls: [Call] = []
        var folderResults: [FolderSwitch] = []
        var hotkeyProblems: [MenuModel.HotKeyProblem?] = []
        // When set, folder switches run against this session with real stores instead of the scripted results
        var forwardingSession: EditorSession?

        func applyPanelSettings(_ settings: PanelSettings) {
            calls.append(.panel(settings))
        }

        func registerHotKey(_ shortcut: Shortcut?) -> MenuModel.HotKeyProblem? {
            calls.append(.hotkey(shortcut))
            return hotkeyProblems.isEmpty ? nil : hotkeyProblems.removeFirst()
        }

        func switchNotesFolder(to directory: URL?) async -> FolderSwitch {
            calls.append(.folder(directory))
            if let forwardingSession {
                let store = directory.map { makeStore(root: $0) }
                return await forwardingSession.setNotesFolder(store, folderKey: directory?.path ?? "")
            }
            return folderResults.isEmpty ? .switched : folderResults.removeFirst()
        }

        func setFolderChoiceAvailable(_ isAvailable: Bool) {
            calls.append(.folderChoice(isAvailable))
        }

        func takeCalls() -> [Call] {
            defer { calls = [] }
            return calls
        }
    }

    @MainActor
    final class Flag {
        var isSet = false
    }

    // Yields the main actor until `condition` holds, so a test waits for an observable state instead of guessing how
    // many yields a task needs
    @MainActor
    func waitUntil(_ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<100_000 where !condition() {
            await Task.yield()
        }
        #expect(condition(), "the awaited condition never became true", sourceLocation: sourceLocation)
    }

    // Whether `action` invalidates what a reader of `session.panelTitle` tracked, so a view driven by it is told
    @MainActor
    func panelTitleChanges<Failure: Error>(
        of session: EditorSession,
        during action: () async throws(Failure) -> Void
    ) async throws(Failure) -> Bool {
        let didChange = Mutex(false)
        withObservationTracking {
            _ = session.panelTitle
        } onChange: {
            didChange.withLock { $0 = true }
        }
        try await action()
        return didChange.withLock { $0 }
    }

    func makeReadOnly(_ directory: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
    }

    func restorePermissions(_ directory: URL) {
        // Cleanup of the temporary root needs write access again; a failure here only leaves a temp folder
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
    }

    func makeStore(
        root: URL,
        fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
        conflictVersions: some ConflictVersionSource = NoConflictVersions()
    ) -> FolderStore {
        FolderStore(
            root: root,
            fileAccess: fileAccess,
            conflictVersions: conflictVersions,
            now: { Date(timeIntervalSince1970: 4_102_444_800) },
            timeZone: { TimeZone(secondsFromGMT: 0) ?? .gmt },
            random: SeededGenerator(seed: 7)
        )
    }

    // A session on `root` that has finished its first scan and shows the folder's last note or a new one
    @MainActor
    struct SessionFixture {
        let session: EditorSession
        let store: FolderStore
        let clock: ManualClock
        let uiState: InMemoryUIState
        let root: URL

        static let folderKey = "notes"

        init(
            root: URL,
            fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
            changes: AsyncStream<FolderChange>? = nil
        ) async {
            self.root = root
            clock = ManualClock()
            uiState = InMemoryUIState()
            store = makeStore(root: root, fileAccess: fileAccess)
            session = EditorSession(clock: clock, uiState: uiState)
            await session.setNotesFolder(store, folderKey: Self.folderKey, changes: changes)
        }
    }

    @MainActor
    final class FakeLoginItemService: LoginItemService {
        struct Failure: Error {}

        var status: LoginItemStatus
        var registerError: (any Error)?
        var unregisterError: (any Error)?
        private(set) var registerCount = 0
        private(set) var unregisterCount = 0
        private(set) var openSystemSettingsCount = 0
        // The status after a successful register, as the system decides it
        var statusAfterRegister: LoginItemStatus = .enabled

        init(status: LoginItemStatus = .disabled) {
            self.status = status
        }

        func register() throws {
            registerCount += 1
            if let registerError { throw registerError }
            status = statusAfterRegister
        }

        func unregister() throws {
            unregisterCount += 1
            if let unregisterError { throw unregisterError }
            status = .disabled
        }

        func openSystemSettings() {
            openSystemSettingsCount += 1
        }
    }

    // Stands in for the font family loader: each call suspends until the test finishes that call, so results can
    // arrive in any order without blocking threads
    final class ControlledFontFamilyLoader: Sendable {
        private struct State {
            var continuations: [CheckedContinuation<[String], Never>] = []
        }

        private let state = Mutex(State())
        private let calls: AsyncStream<Void>
        private let called: AsyncStream<Void>.Continuation

        init() {
            (calls, called) = AsyncStream.makeStream()
        }

        func load() async -> [String] {
            await withCheckedContinuation { continuation in
                state.withLock { $0.continuations.append(continuation) }
                called.yield()
            }
        }

        // Returns once the loader has been called at least `times` times
        func waitUntilCalled(times: Int) async {
            var iterator = calls.makeAsyncIterator()
            var seen = 0
            while seen < times {
                guard await iterator.next() != nil else {
                    return
                }
                seen += 1
            }
        }

        // `call` is the zero-based index of the call, in the order the loader was called
        func resume(call: Int, with families: [String]) {
            let continuation = state.withLock { $0.continuations[call] }
            continuation.resume(returning: families)
        }
    }
#endif
