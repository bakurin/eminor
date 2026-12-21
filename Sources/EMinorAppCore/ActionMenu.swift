#if os(macOS)
    /// The content of the panel's action menu for the current panel state.
    public enum ActionMenu {
        public struct Item: Equatable, Sendable {
            public let action: PanelAction
            public let isEnabled: Bool
            public let isChecked: Bool
            /// Whether the note Pin acts on is pinned, so the title can read Pin or Unpin; `false` for other actions
            public let isPinned: Bool

            init(action: PanelAction, isEnabled: Bool, isChecked: Bool, isPinned: Bool = false) {
                self.action = action
                self.isEnabled = isEnabled
                self.isChecked = isChecked
                self.isPinned = isPinned
            }
        }

        /// A group of items shown as a submenu
        public struct Submenu: Equatable, Sendable {
            public let items: [Item]

            /// Whether any item is enabled
            public var isEnabled: Bool {
                items.contains(where: \.isEnabled)
            }
        }

        public enum Entry: Equatable, Sendable {
            case item(Item)
            case submenu(Submenu)
            case separator
        }

        /// Whether the Export items and Copy as Markdown are available; the panel's shortcut for Copy as Markdown
        /// applies the same rule.
        public static func canExportNote(hasFolder: Bool, hasNote: Bool, canExport: Bool) -> Bool {
            hasFolder && hasNote && canExport
        }

        /// The ordered entries of the menu
        ///
        /// Without a folder there is no editor, so New Note, Open Note… and Move to Trash are disabled. Move to Trash
        /// is also disabled when `canTrash` is `false`. Pin Note sits before Move to Trash, is disabled without a
        /// folder or when `canTogglePin` is `false`, and carries `isPinned`. Open Note… is checked while the switcher
        /// is open.
        /// Note Info is disabled without a folder or a note and is checked while the note info overlay is open.
        /// Show in Finder is disabled without a folder or when `canShowInFinder` is `false`, and is never checked.
        /// Markdown Mode is disabled without a folder or a note and is checked while the note is shown in Markdown.
        /// Back and Forward are disabled without a folder and while `history` has no note in their direction; the
        /// switcher and the note info do not affect them.
        /// The Export items are disabled without a folder or a note and when `canExport` is `false`; the switcher
        /// does not affect them. Copy as Markdown follows the same rules.
        public static func entries(
            hasFolder: Bool,
            hasNote: Bool,
            canTrash: Bool,
            canTogglePin: Bool,
            isPinned: Bool,
            canExport: Bool,
            canShowInFinder: Bool,
            isSwitcherPresented: Bool,
            isNoteInfoPresented: Bool,
            isMarkdownMode: Bool,
            history: HistoryAvailability
        ) -> [Entry] {
            func item(
                _ action: PanelAction,
                isEnabled: Bool = true,
                isChecked: Bool = false,
                isPinned: Bool = false
            ) -> Entry {
                .item(Item(action: action, isEnabled: isEnabled, isChecked: isChecked, isPinned: isPinned))
            }
            let canExportNote = Self.canExportNote(hasFolder: hasFolder, hasNote: hasNote, canExport: canExport)
            return [
                item(.newNote, isEnabled: hasFolder),
                item(.openNote, isEnabled: hasFolder, isChecked: isSwitcherPresented),
                item(.noteInfo, isEnabled: hasFolder && hasNote, isChecked: isNoteInfoPresented),
                item(.showInFinder, isEnabled: hasFolder && canShowInFinder),
                item(.toggleMarkdownMode, isEnabled: hasFolder && hasNote, isChecked: isMarkdownMode),
                .separator,
                item(.back, isEnabled: hasFolder && history.canGoBack),
                item(.forward, isEnabled: hasFolder && history.canGoForward),
                .separator,
                .submenu(
                    Submenu(
                        items: [
                            Item(action: .exportMarkdown, isEnabled: canExportNote, isChecked: false),
                            Item(action: .exportPDF, isEnabled: canExportNote, isChecked: false),
                        ]
                    )
                ),
                item(.copyAsMarkdown, isEnabled: canExportNote),
                .separator,
                item(.togglePin, isEnabled: hasFolder && canTogglePin, isPinned: isPinned),
                item(.moveToTrash, isEnabled: hasFolder && canTrash),
                .separator,
                item(.openSettings),
                item(.hidePanel),
            ]
        }
    }
#endif
