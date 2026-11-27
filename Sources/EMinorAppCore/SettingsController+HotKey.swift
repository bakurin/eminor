#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import Foundation

    extension SettingsController {
        /// Registers and stores the global shortcut; `nil` disables it.
        ///
        /// Ends shortcut recording. The previous shortcut stays active when the new one is refused or not stored.
        public func setHotKey(_ shortcut: Shortcut?) async throws(HotKeyChangeError) {
            let store = configStore
            let outcome = await enqueue { () async -> Result<Void, HotKeyChangeError> in
                guard self.access == .editable else {
                    self.endRecordingShortcut()
                    return .failure(.notEditable)
                }
                self.isRecordingShortcut = false
                switch self.applier.registerHotKey(shortcut) {
                case .unavailable?:
                    self.restoreHotKey()
                    return .failure(.unavailable)
                case .optionOnly?:
                    self.restoreHotKey()
                    return .failure(.optionOnly)
                case nil:
                    break
                }
                switch await Self.perform({ try store.update { try $0.set(.hotkey, to: shortcut?.description ?? "") } })
                {
                case .success(let file):
                    let new = UserSettings(file: file, homeDirectory: self.homeDirectory)
                    self.appliedHotKey = .some(new.hotkey)
                    await self.apply(new, access: new.isReadOnly ? .readOnly : .editable)
                    return .success(())
                case .failure(let failure):
                    self.restoreHotKey()
                    switch await self.handle(failure) {
                    case .notSaved, .invalidValue:
                        return .failure(.notSaved)
                    case .notEditable:
                        return .failure(.notEditable)
                    }
                }
            }.value
            try outcome.get()
        }

        /// Suspends the global shortcut so the recorder can capture the current one.
        public func beginRecordingShortcut() {
            guard !isRecordingShortcut else {
                return
            }
            isRecordingShortcut = true
            _ = applier.registerHotKey(nil)
        }

        /// Activates the shortcut from the config file again.
        public func endRecordingShortcut() {
            guard isRecordingShortcut else {
                return
            }
            isRecordingShortcut = false
            restoreHotKey()
        }

        private func restoreHotKey() {
            _ = applier.registerHotKey(settings.hotkey)
        }
    }
#endif
