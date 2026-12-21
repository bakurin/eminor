#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct FormatBarTests {
        private static let all = Set(FormatCommand.allCases)

        private static func current(
            _ commands: Set<FormatCommand> = [],
            available: Set<FormatCommand> = all
        ) -> FormatState {
            FormatState(commands: commands, isCurrent: true, availableCommands: available)
        }

        @Test
        func theButtonsAreInTheSpecsOrder() {
            #expect(
                FormatBar.Button.allCases == [
                    .headingMenu, .bold, .italic, .strikethrough, .inlineCode, .link, .bulletedList, .numberedList,
                    .taskList, .quote, .codeBlock,
                ]
            )
        }

        private static let buttonCommands: [(FormatBar.Button, [FormatCommand])] = [
            (.headingMenu, [.heading1, .heading2, .heading3]),
            (.bold, [.bold]),
            (.italic, [.italic]),
            (.strikethrough, [.strikethrough]),
            (.inlineCode, [.inlineCode]),
            (.link, [.link]),
            (.bulletedList, [.bulletedList]),
            (.numberedList, [.numberedList]),
            (.taskList, [.taskList]),
            (.quote, [.quote]),
            (.codeBlock, [.codeBlock]),
        ]

        @Test(arguments: buttonCommands)
        private func aButtonRunsItsCommands(_ testCase: (button: FormatBar.Button, commands: [FormatCommand])) {
            #expect(testCase.button.commands == testCase.commands)
        }

        private static let pressed: [(commands: Set<FormatCommand>, buttons: Set<FormatBar.Button>)] = [
            ([], []),
            ([.bold], [.bold]),
            ([.bold, .italic, .link], [.bold, .italic, .link]),
            ([.bulletedList, .quote], [.bulletedList, .quote]),
            ([.codeBlock], [.codeBlock]),
            ([.heading1], [.headingMenu]),
            ([.heading2, .bold], [.headingMenu, .bold]),
            ([.heading3], [.headingMenu]),
        ]

        @Test(arguments: pressed)
        private func pressedButtonsFollowTheCheckedCommands(
            _ testCase: (commands: Set<FormatCommand>, buttons: Set<FormatBar.Button>)
        ) {
            let state = FormatBar.State(formatState: Self.current(testCase.commands), previous: nil)

            #expect(state.pressedButtons == testCase.buttons)
        }

        private static let levels: [(FormatCommand, Int)] = [(.heading1, 1), (.heading2, 2), (.heading3, 3)]

        @Test(arguments: levels)
        private func theHeadingLevelIsTheCheckedOne(_ testCase: (command: FormatCommand, level: Int)) {
            let state = FormatBar.State(formatState: Self.current([testCase.command]), previous: nil)

            #expect(state.headingLevel == testCase.level)
        }

        @Test
        func withoutAHeadingThereIsNoLevel() {
            let state = FormatBar.State(formatState: Self.current([.bold]), previous: nil)

            #expect(state.headingLevel == nil)
        }

        @Test
        func everyButtonIsEnabledWhenEveryCommandIsAvailable() {
            let state = FormatBar.State(formatState: Self.current(), previous: nil)

            #expect(state.enabledButtons == Set(FormatBar.Button.allCases))
        }

        @Test
        func inCodeOnlyCodeBlockIsEnabled() {
            let state = FormatBar.State(formatState: Self.current(available: [.codeBlock]), previous: nil)

            #expect(state.enabledButtons == [.codeBlock])
        }

        @Test
        func theHeadingMenuIsEnabledWhileAnyHeadingCommandIs() {
            let state = FormatBar.State(formatState: Self.current(available: [.heading2, .bold]), previous: nil)

            #expect(state.enabledButtons == [.headingMenu, .bold])
        }

        @Test
        func aStateThatIsNotCurrentKeepsThePreviousPressedStatesAndEnablesEverything() {
            let previous = FormatBar.State(
                pressedButtons: [.headingMenu, .bold],
                headingLevel: 2,
                enabledButtons: [.codeBlock]
            )
            let stale = FormatState(commands: [.italic], isCurrent: false, availableCommands: [.codeBlock])

            let state = FormatBar.State(formatState: stale, previous: previous)

            #expect(state.pressedButtons == [.headingMenu, .bold])
            #expect(state.headingLevel == 2)
            #expect(state.enabledButtons == Set(FormatBar.Button.allCases))
        }

        @Test
        func aStateThatIsNotCurrentWithoutAPreviousOneHasNothingPressed() {
            let state = FormatBar.State(formatState: FormatState(), previous: nil)

            #expect(state.pressedButtons.isEmpty)
            #expect(state.headingLevel == nil)
            #expect(state.enabledButtons == Set(FormatBar.Button.allCases))
        }
    }
#endif
