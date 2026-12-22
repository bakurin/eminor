#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import Foundation

    extension SettingsController {
        /// Stores the theme and applies it.
        public func setAppearance(_ appearance: Appearance) async throws(SettingsChangeError) {
            try await write(.appearance, appearance.rawValue)
        }

        /// Stores the font of all text except code and applies it.
        public func setTextFont(_ textFont: TextFont) async throws(SettingsChangeError) {
            try await write(.textFont, textFont.rawValue)
        }

        /// Stores the font of code blocks and inline code and applies it.
        public func setCodeFont(_ codeFont: CodeFont) async throws(SettingsChangeError) {
            try await write(.codeFont, codeFont.rawValue)
        }

        /// Stores the font size and applies it.
        ///
        /// - Throws: ``SettingsChangeError/invalidValue`` when `fontSize` is outside 10 to 32.
        public func setFontSize(_ fontSize: Int) async throws(SettingsChangeError) {
            try await write(.fontSize, String(fontSize), isValid: UserSettings.fontSizeRange.contains(fontSize))
        }

        /// Stores whether the panel hides when the app is deactivated and applies it.
        public func setHidesOnDeactivate(_ hidesOnDeactivate: Bool) async throws(SettingsChangeError) {
            try await write(.hideOnDeactivate, hidesOnDeactivate ? "true" : "false")
        }

        /// Stores whether the panel floats above other windows and applies it.
        public func setAlwaysOnTop(_ isAlwaysOnTop: Bool) async throws(SettingsChangeError) {
            try await write(.alwaysOnTop, isAlwaysOnTop ? "true" : "false")
        }

        /// Stores whether the panel hides its scroll bars and applies it.
        public func setHidesScrollBars(_ hidesScrollBars: Bool) async throws(SettingsChangeError) {
            try await write(.hideScrollBars, hidesScrollBars ? "true" : "false")
        }

        /// Stores the panel opacity while it is not the key window and applies it.
        ///
        /// - Throws: ``SettingsChangeError/invalidValue`` when `inactiveOpacity` is outside ``UserSettings/inactiveOpacityRange``.
        public func setInactiveOpacity(_ inactiveOpacity: Int) async throws(SettingsChangeError) {
            try await write(
                .inactiveOpacity,
                String(inactiveOpacity),
                isValid: UserSettings.inactiveOpacityRange.contains(inactiveOpacity)
            )
        }

        /// Stores the mode an existing note with text opens in and applies it.
        public func setOpenNotesIn(_ openNotesIn: NoteOpenMode) async throws(SettingsChangeError) {
            try await write(.openNotesIn, openNotesIn.rawValue)
        }

        /// Stores whether the editor shows the format bar and applies it.
        public func setShowsFormatBar(_ showsFormatBar: Bool) async throws(SettingsChangeError) {
            try await write(.formatBar, showsFormatBar ? "true" : "false")
        }

        private func write(
            _ key: SettingKey,
            _ text: String,
            isValid: Bool = true
        ) async throws(SettingsChangeError) {
            let store = configStore
            let outcome = await enqueue { () async -> Result<Void, SettingsChangeError> in
                guard self.access == .editable else {
                    return .failure(.notEditable)
                }
                guard isValid else {
                    return .failure(.invalidValue)
                }
                switch await Self.perform({ try store.update { try $0.set(key, to: text) } }) {
                case .success(let file):
                    let new = UserSettings(file: file, homeDirectory: self.homeDirectory)
                    await self.apply(new, access: new.isReadOnly ? .readOnly : .editable)
                    return .success(())
                case .failure(let failure):
                    return .failure(await self.handle(failure))
                }
            }.value
            try outcome.get()
        }

        func handle(_ failure: WriteFailure) async -> SettingsChangeError {
            switch failure {
            case .invalidValue:
                return .invalidValue
            case .config(.writeFailed):
                return .notSaved
            case .config(let error):
                if case .newerVersion = error {
                    return .notEditable
                }
                await handleUnusable(Self.problem(for: error))
                return .notEditable
            }
        }

        // Any error that is not a ConfigError comes from a rejected value
        @concurrent
        static func perform(
            _ work: @Sendable () throws -> ConfigFile
        ) async -> Result<ConfigFile, WriteFailure> {
            do {
                return .success(try work())
            } catch let error as ConfigError {
                return .failure(.config(error))
            } catch {
                return .failure(.invalidValue)
            }
        }
    }
#endif
