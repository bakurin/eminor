#if os(macOS)
    /// The content of the panel's action menu for the current panel state.
    public enum ActionMenu {
        public struct Item: Equatable, Sendable {
            public let action: PanelAction
            public let isEnabled: Bool
            public let isChecked: Bool
        }

        public enum Entry: Equatable, Sendable {
            case item(Item)
            case separator
        }

        /// The ordered entries of the menu
        ///
        /// Without a folder there is no editor, so New Note, Open Note… and Move to Trash are disabled. Move to Trash
        /// is also disabled when there is nothing to move to the trash. Open Note… is checked while the switcher is
        /// open.
        /// Note Info is disabled without a folder or a note and is checked while the note info overlay is open.
        /// Preview is disabled without a folder or a note and is checked while the note is shown in Preview.
        public static func entries(
            hasFolder: Bool,
            hasNote: Bool,
            canTrashCurrent: Bool,
            isSwitcherPresented: Bool,
            isNoteInfoPresented: Bool,
            isPreviewing: Bool
        ) -> [Entry] {
            func item(_ action: PanelAction, isEnabled: Bool = true, isChecked: Bool = false) -> Entry {
                .item(Item(action: action, isEnabled: isEnabled, isChecked: isChecked))
            }
            return [
                item(.newNote, isEnabled: hasFolder),
                item(.openNote, isEnabled: hasFolder, isChecked: isSwitcherPresented),
                item(.noteInfo, isEnabled: hasFolder && hasNote, isChecked: isNoteInfoPresented),
                item(.togglePreview, isEnabled: hasFolder && hasNote, isChecked: isPreviewing),
                .separator,
                item(.moveToTrash, isEnabled: hasFolder && canTrashCurrent),
                .separator,
                item(.openSettings),
                item(.hidePanel),
            ]
        }
    }
#endif
