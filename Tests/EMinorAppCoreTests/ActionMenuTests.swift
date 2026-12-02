#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct ActionMenuTests {
        private func item(_ action: PanelAction, isEnabled: Bool = true, isChecked: Bool = false) -> ActionMenu.Entry {
            .item(ActionMenu.Item(action: action, isEnabled: isEnabled, isChecked: isChecked))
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
                canTrashCurrent: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isPreviewing: false
            )
            #expect(
                entries == [
                    item(.newNote),
                    item(.openNote),
                    item(.noteInfo),
                    item(.togglePreview),
                    .separator,
                    item(.moveToTrash),
                    .separator,
                    item(.openSettings),
                    item(.hidePanel),
                ]
            )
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
                canTrashCurrent: canTrash,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isPreviewing: false
            )
            #expect(entry(.newNote, in: entries) == item(.newNote, isEnabled: newNote))
            #expect(entry(.openNote, in: entries) == item(.openNote, isEnabled: openNote))
            #expect(entry(.moveToTrash, in: entries) == item(.moveToTrash, isEnabled: trash))
            #expect(entry(.openSettings, in: entries) == item(.openSettings))
            #expect(entry(.hidePanel, in: entries) == item(.hidePanel))
        }

        @Test(arguments: [true, false])
        func openNoteIsCheckedWhileTheSwitcherIsOpen(isSwitcherPresented: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrashCurrent: true,
                isSwitcherPresented: isSwitcherPresented,
                isNoteInfoPresented: false,
                isPreviewing: false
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
                canTrashCurrent: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isPreviewing: false
            )
            #expect(entry(.noteInfo, in: entries) == item(.noteInfo, isEnabled: enabled))
        }

        @Test(arguments: [true, false])
        func noteInfoIsCheckedWhileItIsOpen(isNoteInfoPresented: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrashCurrent: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: isNoteInfoPresented,
                isPreviewing: false
            )
            #expect(entry(.noteInfo, in: entries) == item(.noteInfo, isChecked: isNoteInfoPresented))
        }

        @Test(arguments: [
            (hasFolder: true, hasNote: true, enabled: true),
            (hasFolder: true, hasNote: false, enabled: false),
            (hasFolder: false, hasNote: true, enabled: false),
            (hasFolder: false, hasNote: false, enabled: false),
        ])
        func previewNeedsAFolderAndANote(hasFolder: Bool, hasNote: Bool, enabled: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: hasFolder,
                hasNote: hasNote,
                canTrashCurrent: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isPreviewing: false
            )
            #expect(entry(.togglePreview, in: entries) == item(.togglePreview, isEnabled: enabled))
        }

        @Test(arguments: [true, false])
        func previewIsCheckedWhileTheNoteIsPreviewed(isPreviewing: Bool) {
            let entries = ActionMenu.entries(
                hasFolder: true,
                hasNote: true,
                canTrashCurrent: true,
                isSwitcherPresented: false,
                isNoteInfoPresented: false,
                isPreviewing: isPreviewing
            )
            #expect(entry(.togglePreview, in: entries) == item(.togglePreview, isChecked: isPreviewing))
        }
    }
#endif
