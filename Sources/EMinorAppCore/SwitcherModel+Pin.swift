#if os(macOS)
    import EMinorCore

    extension SwitcherModel {
        /// Whether ``togglePinSelected()`` can change the selected note: its file is readable, on the device and has
        /// valid frontmatter.
        public var canPinSelected: Bool {
            guard isPresented, tagField == nil, let path = selectedPath, let row = summary(at: path) else {
                return false
            }
            return row.isReadable && row.isDownloaded && !row.isFrontmatterInvalid
        }

        /// Pins the selected note, or unpins it when it is pinned, and keeps the switcher open with the note still
        /// selected. The open note's unsaved text is saved first.
        ///
        /// - Returns: `true` when the state changed, or when the tag field is open and the key is ignored; `false`
        ///   when the selected row cannot be pinned or the write failed, so the caller beeps.
        public func togglePinSelected() async -> Bool {
            if tagField != nil {
                return true
            }
            guard canPinSelected, let path = selectedPath, let row = summary(at: path) else {
                return false
            }
            let generation = presentationGeneration
            do {
                try await session.setPinned(!row.isPinned, of: path)
            } catch {
                return false
            }
            if generation == presentationGeneration {
                await refresh()
            }
            return true
        }
    }
#endif
