#if os(macOS)
    import EMinorCore

    extension SwitcherModel {
        /// Opens the tag field on the selected row, filled with its tags as written. Does nothing without a
        /// selection, or when the field is already open on that row.
        public func beginTagEdit() {
            guard isPresented, let path = selectedPath, tagField?.path != path,
                let row = summary(at: path)
            else {
                return
            }
            tagFieldGeneration += 1
            tagField = TagField(path: path, text: TagListInput.text(for: row.tags))
        }

        /// Replaces the tag field's text and clears the errors of the previous commit.
        public func setTagText(_ text: String) {
            tagField?.setText(text)
        }

        /// Writes the tag field's tags to its note and closes the field.
        ///
        /// Invalid words or a failed write keep the field open and are reported by it; nothing is written for
        /// invalid words. A call while a commit is in flight is ignored, and a commit that finishes after the field
        /// was cancelled or reopened leaves the field as it is.
        public func commitTagEdit() async {
            guard let field = tagField, !isCommittingTags else {
                return
            }
            let tags: [Tag]
            switch TagListInput.parse(field.text) {
            case .success(let parsed):
                tags = parsed
            case .failure(let invalid):
                tagField?.reportInvalid(invalid.names)
                return
            }
            isCommittingTags = true
            defer { isCommittingTags = false }
            let generation = tagFieldGeneration
            do {
                try await session.setTags(tags, of: field.path)
            } catch {
                if generation == tagFieldGeneration {
                    tagField?.failure = error
                }
                return
            }
            guard generation == tagFieldGeneration else {
                return
            }
            await refresh()
            if generation == tagFieldGeneration {
                cancelTagField()
            }
        }
    }
#endif
