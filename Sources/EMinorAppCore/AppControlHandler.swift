#if os(macOS)
    import EMinorCore

    /// Executes the control protocol's commands against the editor session and the panel.
    @MainActor
    public final class AppControlHandler: ControlHandling {
        private let session: EditorSession
        private let panel: any PanelControlling
        private let version: String

        /// - Parameter version: the app version `ping` reports.
        public init(session: EditorSession, panel: any PanelControlling, version: String) {
            self.session = session
            self.panel = panel
            self.version = version
        }

        public func handle(_ command: ControlCommand) async throws(ControlError) -> ControlResult {
            switch command {
            case .ping:
                return .ping(app: version)
            case .panelShow:
                panel.show()
                return .panel(isVisible: true)
            case .panelHide:
                panel.hide()
                return .panel(isVisible: false)
            case .panelToggle:
                if panel.isVisible {
                    panel.hide()
                } else {
                    panel.show()
                }
                return .panel(isVisible: panel.isVisible)
            case .noteOpen(let ref, let mode):
                return try await openNote(ref: ref, mode: mode)
            }
        }

        private func openNote(ref: String, mode: NoteOpenMode?) async throws(ControlError) -> ControlResult {
            do {
                let opened = try await session.open(ref: ref, mode: mode)
                panel.show()
                return .noteOpened(id: opened.id, path: opened.path)
            } catch {
                if case .leave = error {
                    // The panel shows the open note and its banner, which explains why it was not left
                    panel.show()
                }
                throw Self.controlError(for: error)
            }
        }

        private static func controlError(for error: OpenError) -> ControlError {
            switch error {
            case .noFolder:
                return ControlError(code: .notFound, message: "no notes folder is set up")
            case .leave:
                return ControlError(code: .internal, message: "could not save the open note")
            case .store(let storeError):
                switch storeError {
                case .unknownRef:
                    return ControlError(code: .notFound, message: "no note matches the ref")
                case .ambiguousRef:
                    return ControlError(code: .ambiguous, message: "the ref matches more than one note")
                case .invalidPath:
                    return ControlError(code: .invalidArgument, message: "the ref is not a valid note path")
                case .notFound:
                    return ControlError(code: .notFound, message: "the note no longer exists")
                default:
                    return ControlError(code: .internal, message: "the note could not be opened")
                }
            }
        }
    }
#endif
