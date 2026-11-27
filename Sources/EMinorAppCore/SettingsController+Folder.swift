#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import Foundation

    extension SettingsController {
        /// Opens `folder` and stores it as `notesDir`.
        ///
        /// The config file is written only after the folder switch succeeded, and the following reload does not
        /// switch again.
        public func chooseNotesFolder(_ folder: URL) async -> FolderChoice {
            let store = configStore
            let home = homeDirectory
            return await enqueue { () async -> FolderChoice in
                guard self.access == .editable else {
                    return .notEditable
                }
                switch await self.applier.switchNotesFolder(to: folder) {
                case .refused:
                    return .refused
                case .unusable:
                    return .unusable
                case .switched:
                    break
                }
                self.folderInUse = folder
                self.folderNotice = nil
                switch await Self.perform({
                    try NotesFolderSetup.choose(folder, configStore: store, homeDirectory: home)
                }) {
                case .success(let file):
                    let new = UserSettings(file: file, homeDirectory: home)
                    self.appliedFolder = .some(new.notesDirectory)
                    await self.apply(new, access: new.isReadOnly ? .readOnly : .editable)
                    return .switched
                case .failure(let failure):
                    _ = await self.handle(failure)
                    // The folder is a valid notes directory value, so the only reachable failures are config errors
                    guard case .config(let error) = failure else {
                        return .switchedButNotSaved(.writeFailed(store.fileURL))
                    }
                    return .switchedButNotSaved(error)
                }
            }.value
        }

        func switchFolder(to target: URL?) async {
            switch await applier.switchNotesFolder(to: target) {
            case .switched:
                folderInUse = target
                folderNotice = nil
            case .refused:
                folderNotice = .switchPending(target)
            case .unusable:
                folderNotice = target.map { .unusable($0) }
            }
        }
    }
#endif
