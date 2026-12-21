#if os(macOS)
    import EMinorCore

    /// The content of the panel's action menu for the current panel state.
    public enum ActionMenu {
        public struct Item: Equatable, Sendable {
            public let action: PanelAction
            public let isEnabled: Bool
            public let isChecked: Bool
            /// Whether the note Pin acts on is pinned, so the title can read Pin or Unpin; `false` for other actions
            public let isPinned: Bool
            /// Whether every task in the selection is checked, so the title can read Check Task or Uncheck Task;
            /// `false` for other actions
            public let isEveryTaskChecked: Bool

            init(
                action: PanelAction,
                isEnabled: Bool,
                isChecked: Bool,
                isPinned: Bool = false,
                isEveryTaskChecked: Bool = false
            ) {
                self.action = action
                self.isEnabled = isEnabled
                self.isChecked = isChecked
                self.isPinned = isPinned
                self.isEveryTaskChecked = isEveryTaskChecked
            }
        }

        /// A group of items shown as a submenu
        public struct Submenu: Equatable, Sendable {
            /// Which submenu this is, so the app can title it
            public enum Kind: Equatable, Sendable {
                case export
                case format
            }

            public let kind: Kind
            public let entries: [Entry]

            /// Whether any item is enabled
            public var isEnabled: Bool {
                entries.contains {
                    if case .item(let item) = $0 {
                        return item.isEnabled
                    }
                    return false
                }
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
        /// The Format submenu follows Markdown Mode. Its items are disabled without a note (`formatState` is `nil`)
        /// and while the switcher or the note info is open, and are checked from `formatState`; Check Task carries
        /// `isEveryTaskChecked`. The submenu ends with Show Format Bar, checked while `showsFormatBar` is on and
        /// enabled while `canChangeSettings` is on, whatever the note and the overlays, so the submenu is enabled
        /// without a note when the settings can be written.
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
            history: HistoryAvailability,
            formatState: FormatState? = nil,
            showsFormatBar: Bool = false,
            canChangeSettings: Bool = false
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
            let canFormat = formatState != nil && !isSwitcherPresented && !isNoteInfoPresented
            func formatItem(_ command: FormatCommand) -> Entry {
                .item(
                    Item(
                        action: .format(command),
                        isEnabled: canFormat,
                        isChecked: formatState?.commands.contains(command) ?? false,
                        isEveryTaskChecked: command == .toggleTask && formatState?.isEveryTaskChecked == true
                    )
                )
            }
            return [
                item(.newNote, isEnabled: hasFolder),
                item(.openNote, isEnabled: hasFolder, isChecked: isSwitcherPresented),
                item(.noteInfo, isEnabled: hasFolder && hasNote, isChecked: isNoteInfoPresented),
                item(.showInFinder, isEnabled: hasFolder && canShowInFinder),
                item(.toggleMarkdownMode, isEnabled: hasFolder && hasNote, isChecked: isMarkdownMode),
                .submenu(
                    Submenu(
                        kind: .format,
                        entries: [
                            formatItem(.bold), formatItem(.italic), formatItem(.strikethrough),
                            formatItem(.inlineCode), formatItem(.link),
                            .separator,
                            formatItem(.heading1), formatItem(.heading2), formatItem(.heading3),
                            .separator,
                            formatItem(.bulletedList), formatItem(.numberedList), formatItem(.taskList),
                            formatItem(.toggleTask),
                            .separator,
                            formatItem(.quote), formatItem(.codeBlock),
                            .separator,
                            item(.toggleFormatBar, isEnabled: canChangeSettings, isChecked: showsFormatBar),
                        ]
                    )
                ),
                .separator,
                item(.back, isEnabled: hasFolder && history.canGoBack),
                item(.forward, isEnabled: hasFolder && history.canGoForward),
                .separator,
                .submenu(
                    Submenu(
                        kind: .export,
                        entries: [
                            item(.exportMarkdown, isEnabled: canExportNote),
                            item(.exportPDF, isEnabled: canExportNote),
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
