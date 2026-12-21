#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct ActionMenuTests {
        private func item(
            _ action: PanelAction,
            isEnabled: Bool = true,
            isChecked: Bool = false,
            isPinned: Bool = false
        ) -> ActionMenu.Entry {
            .item(ActionMenu.Item(action: action, isEnabled: isEnabled, isChecked: isChecked, isPinned: isPinned))
        }

        private func exportSubmenu(isEnabled: Bool = true) -> ActionMenu.Entry {
            .submenu(
                ActionMenu.Submenu(
                    items: [
                        ActionMenu.Item(
                            action: .exportMarkdown,
                            isEnabled: isEnabled,
                            isChecked: false,
                            isPinned: false
                        ),
                        ActionMenu.Item(action: .exportPDF, isEnabled: isEnabled, isChecked: false, isPinned: false),
                    ]
                )
            )
        }

        private func submenu(in entries: [ActionMenu.Entry]) -> ActionMenu.Submenu? {
            for entry in entries {
                if case .submenu(let submenu) = entry {
                    return submenu
                }
            }
            return nil
        }

        private func entry(_ action: PanelAction, in entries: [ActionMenu.Entry]) -> ActionMenu.Entry? {
            entries.first {
                if case .item(let item) = $0 {
                    return item.action == action
                }
                return false
            }
        }

        @Test
        func defaultEntriesHaveFixedOrderAndSeparators() {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(
                entries == [
                    item(.newNote),
                    item(.openNote),
                    item(.noteInfo),
                    item(.showInFinder),
                    item(.toggleMarkdownMode),
                    .separator,
                    item(.back),
                    item(.forward),
                    .separator,
                    exportSubmenu(),
                    item(.copyAsMarkdown),
                    .separator,
                    item(.togglePin),
                    item(.moveToTrash),
                    .separator,
                    item(.openSettings),
                    item(.hidePanel),
                ]
            )
        }

        @Test(arguments: [
            (hasFolder: true, canTogglePin: true, isPinned: true, enabled: true),
            (hasFolder: true, canTogglePin: true, isPinned: false, enabled: true),
            (hasFolder: true, canTogglePin: false, isPinned: false, enabled: false),
            (hasFolder: false, canTogglePin: true, isPinned: false, enabled: false),
        ])
        func pinCarriesItsStateAndNeedsATarget(hasFolder: Bool, canTogglePin: Bool, isPinned: Bool, enabled: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: true,
                canTrash: true,
                canTogglePin: canTogglePin,
                isPinned: isPinned,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.togglePin, in: entries) == item(.togglePin, isEnabled: enabled, isPinned: isPinned))
        }

        @Test
        func pinSitsRightBeforeMoveToTrash() {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            let pinIndex = entries.firstIndex(of: item(.togglePin))
            let trashIndex = entries.firstIndex(of: item(.moveToTrash))
            #expect(pinIndex != nil)
            #expect(trashIndex == pinIndex.map { $0 + 1 })
        }

        @Test(arguments: [
            (hasFolder: true, canTrash: true, newNote: true, openNote: true, trash: true),
            (hasFolder: true, canTrash: false, newNote: true, openNote: true, trash: false),
            (hasFolder: false, canTrash: true, newNote: false, openNote: false, trash: false),
            (hasFolder: false, canTrash: false, newNote: false, openNote: false, trash: false),
        ])
        func enabledStateFollowsFolderAndTrashAvailability(
            hasFolder: Bool,
            canTrash: Bool,
            newNote: Bool,
            openNote: Bool,
            trash: Bool
        ) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: true,
                canTrash: canTrash,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.newNote, in: entries) == item(.newNote, isEnabled: newNote))
            #expect(entry(.openNote, in: entries) == item(.openNote, isEnabled: openNote))
            #expect(entry(.moveToTrash, in: entries) == item(.moveToTrash, isEnabled: trash))
            #expect(entry(.openSettings, in: entries) == item(.openSettings))
            #expect(entry(.hidePanel, in: entries) == item(.hidePanel))
        }

        @Test(arguments: [
            (hasFolder: true, canGoBack: true, canGoForward: true, back: true, forward: true),
            (hasFolder: true, canGoBack: true, canGoForward: false, back: true, forward: false),
            (hasFolder: true, canGoBack: false, canGoForward: true, back: false, forward: true),
            (hasFolder: false, canGoBack: true, canGoForward: true, back: false, forward: false),
        ])
        func backAndForwardFollowTheFolderAndTheHistory(
            hasFolder: Bool,
            canGoBack: Bool,
            canGoForward: Bool,
            back: Bool,
            forward: Bool
        ) {
            for (isSwitcherPresented, isNoteInfoPresented) in [(false, false), (true, false), (false, true)] {
                let entries = ActionMenu.entries(
                    hasFolder: hasFolder,
                    hasNote: false,
                    canTrash: true,
                    canTogglePin: true,
                    isPinned: false,
                    canExport: true,
                    canShowInFinder: true,
                    isSwitcherPresented: isSwitcherPresented,
                    isNoteInfoPresented: isNoteInfoPresented,
                    isMarkdownMode: false,
                    history: HistoryAvailability(canGoBack: canGoBack, canGoForward: canGoForward)
                )
                #expect(entry(.back, in: entries) == item(.back, isEnabled: back))
                #expect(entry(.forward, in: entries) == item(.forward, isEnabled: forward))
            }
        }

        @Test(arguments: [true, false])
        func openNoteIsCheckedWhileTheSwitcherIsOpen(isSwitcherPresented: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: isSwitcherPresented,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.openNote, in: entries) == item(.openNote, isChecked: isSwitcherPresented))
        }

        @Test(arguments: [
            (hasFolder: true, hasNote: true, enabled: true),
            (hasFolder: true, hasNote: false, enabled: false),
            (hasFolder: false, hasNote: true, enabled: false),
            (hasFolder: false, hasNote: false, enabled: false),
        ])
        func noteInfoNeedsAFolderAndANote(hasFolder: Bool, hasNote: Bool, enabled: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: hasNote,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.noteInfo, in: entries) == item(.noteInfo, isEnabled: enabled))
        }

        @Test(arguments: [true, false])
        func noteInfoIsCheckedWhileItIsOpen(isNoteInfoPresented: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: isNoteInfoPresented,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.noteInfo, in: entries) == item(.noteInfo, isChecked: isNoteInfoPresented))
        }

        @Test(arguments: [
            (hasFolder: true, hasNote: true, enabled: true),
            (hasFolder: true, hasNote: false, enabled: false),
            (hasFolder: false, hasNote: true, enabled: false),
            (hasFolder: false, hasNote: false, enabled: false),
        ])
        func markdownModeNeedsAFolderAndANote(hasFolder: Bool, hasNote: Bool, enabled: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: hasNote,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.toggleMarkdownMode, in: entries) == item(.toggleMarkdownMode, isEnabled: enabled))
        }

        @Test(arguments: [
            (hasFolder: true, canShowInFinder: true, enabled: true),
            (hasFolder: true, canShowInFinder: false, enabled: false),
            (hasFolder: false, canShowInFinder: true, enabled: false),
            (hasFolder: false, canShowInFinder: false, enabled: false),
        ])
        func showInFinderNeedsAFolderAndARevealableNote(hasFolder: Bool, canShowInFinder: Bool, enabled: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: canShowInFinder,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.showInFinder, in: entries) == item(.showInFinder, isEnabled: enabled))
        }

        @Test(arguments: [
            (true, true, true), (true, true, false), (true, false, true), (true, false, false),
            (false, true, true), (false, true, false), (false, false, true), (false, false, false),
        ])
        func showInFinderIsNeverChecked(isSwitcherPresented: Bool, isNoteInfoPresented: Bool, isMarkdownMode: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: isSwitcherPresented,
                isNoteInfoPresented: isNoteInfoPresented,
                isMarkdownMode: isMarkdownMode,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.showInFinder, in: entries) == item(.showInFinder))
        }

        @Test(arguments: [true, false])
        func markdownModeIsCheckedWhileTheNoteIsShownInMarkdown(isMarkdownMode: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: true,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: isMarkdownMode,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.toggleMarkdownMode, in: entries) == item(.toggleMarkdownMode, isChecked: isMarkdownMode))
        }

        @Test(arguments: [
            (hasFolder: true, hasNote: true, canExport: true, enabled: true),
            (hasFolder: false, hasNote: true, canExport: true, enabled: false),
            (hasFolder: true, hasNote: false, canExport: true, enabled: false),
            (hasFolder: true, hasNote: true, canExport: false, enabled: false),
            (hasFolder: false, hasNote: false, canExport: false, enabled: false),
        ])
        func exportNeedsAFolderANoteAndExportableText(
            hasFolder: Bool,
            hasNote: Bool,
            canExport: Bool,
            enabled: Bool
        ) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: hasNote,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: canExport,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entries.contains(exportSubmenu(isEnabled: enabled)))
            #expect(submenu(in: entries)?.isEnabled == enabled)
        }

        @Test
        func submenuIsEnabledWhenAnyItemIsEnabled() {
            let submenu = ActionMenu.Submenu(
                items: [
                    ActionMenu.Item(action: .exportMarkdown, isEnabled: false, isChecked: false, isPinned: false),
                    ActionMenu.Item(action: .exportPDF, isEnabled: true, isChecked: false, isPinned: false),
                ]
            )
            #expect(submenu.isEnabled)
            #expect(!ActionMenu.Submenu(items: []).isEnabled)
        }

        @Test(arguments: [true, false], [true, false])
        func exportIgnoresTheOverlayAndModeState(isSwitcherPresented: Bool, isNoteInfoPresented: Bool) {
            for isMarkdownMode in [true, false] {
                let entries = ActionMenu.entries(
                    hasFolder: true,
                    hasNote: true,
                    canTrash: true,
                    canTogglePin: true,
                    isPinned: false,
                    canExport: true,
                    canShowInFinder: true,
                    isSwitcherPresented: isSwitcherPresented,
                    isNoteInfoPresented: isNoteInfoPresented,
                    isMarkdownMode: isMarkdownMode,
                    history: HistoryAvailability(canGoBack: true, canGoForward: true)
                )
                #expect(entries.contains(exportSubmenu()))
            }
        }

        @Test(arguments: [
            (hasFolder: true, hasNote: true, canExport: true, enabled: true),
            (hasFolder: false, hasNote: true, canExport: true, enabled: false),
            (hasFolder: true, hasNote: false, canExport: true, enabled: false),
            (hasFolder: true, hasNote: true, canExport: false, enabled: false),
        ])
        func copyAsMarkdownNeedsAFolderANoteAndText(hasFolder: Bool, hasNote: Bool, canExport: Bool, enabled: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: hasNote,
                canTrash: true,
                canTogglePin: true,
                isPinned: false,
                canExport: canExport,
                canShowInFinder: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isMarkdownMode: false,
                history: HistoryAvailability(canGoBack: true, canGoForward: true)
            )
            #expect(entry(.copyAsMarkdown, in: entries) == item(.copyAsMarkdown, isEnabled: enabled))
        }
    }
#endif
