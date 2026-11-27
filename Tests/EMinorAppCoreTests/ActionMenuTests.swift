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
            let entries = ActionMenu.entries(hasFolder: true, canTrashCurrent: true, isSwitcherPresented: false)
            #expect(
                entries == [
                    item(.newNote),
                    item(.openNote),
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
                canTrashCurrent: canTrash,
                isSwitcherPresented: false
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
                canTrashCurrent: true,
                isSwitcherPresented: isSwitcherPresented
            )
            #expect(entry(.openNote, in: entries) == item(.openNote, isChecked: isSwitcherPresented))
        }
    }
#endif
