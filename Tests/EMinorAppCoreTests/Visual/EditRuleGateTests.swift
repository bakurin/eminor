#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct EditRuleGateTests {
        private struct Case: Sendable {
            let mode: NoteOpenMode
            let kind: EditKind
            let pairs: Bool
            let backspace: Bool
        }

        private static let cases: [Case] = [
            Case(mode: .visual, kind: .typing, pairs: true, backspace: false),
            Case(mode: .visual, kind: .delete, pairs: true, backspace: true),
            Case(mode: .visual, kind: .cut, pairs: true, backspace: false),
            Case(mode: .visual, kind: .paste, pairs: true, backspace: false),
            Case(mode: .markdown, kind: .typing, pairs: false, backspace: false),
            Case(mode: .markdown, kind: .delete, pairs: false, backspace: true),
            Case(mode: .markdown, kind: .cut, pairs: false, backspace: false),
            Case(mode: .markdown, kind: .paste, pairs: false, backspace: false),
        ]

        @Test(arguments: cases)
        private func theModeAndTheKindChooseTheRules(_ testCase: Case) {
            let decision = EditRuleGate(mode: testCase.mode).decision(for: testCase.kind)

            #expect(decision.appliesPairRules == testCase.pairs)
            #expect(decision.appliesItemMarkerBackspace == testCase.backspace)
        }

        private static let circumstances: [EditRuleGate.Circumstances] = [
            EditRuleGate.Circumstances(isUndoingOrRedoing: true),
            EditRuleGate.Circumstances(hasMarkedText: true),
            EditRuleGate.Circumstances(isAppEdit: true),
        ]

        @Test(arguments: circumstances, [NoteOpenMode.visual, .markdown])
        private func theRulesStandDownAroundUndoCompositionAndAppEdits(
            _ circumstances: EditRuleGate.Circumstances,
            _ mode: NoteOpenMode
        ) {
            for kind in [EditKind.typing, .delete, .cut, .paste] {
                let decision = EditRuleGate(mode: mode).decision(for: kind, circumstances: circumstances)

                #expect(!decision.appliesPairRules)
                #expect(!decision.appliesItemMarkerBackspace)
                #expect(!decision.appliesKeyRules)
            }
        }

        @Test(arguments: [NoteOpenMode.visual, .markdown])
        private func theSlashMenuOpensInBothModes(_ mode: NoteOpenMode) {
            #expect(EditRuleGate(mode: mode).allowsSlashMenu())
        }

        @Test(arguments: circumstances, [NoteOpenMode.visual, .markdown])
        private func theSlashMenuStaysClosedAroundUndoCompositionAndAppEdits(
            _ circumstances: EditRuleGate.Circumstances,
            _ mode: NoteOpenMode
        ) {
            #expect(!EditRuleGate(mode: mode).allowsSlashMenu(circumstances: circumstances))
        }

        @Test(arguments: [NoteOpenMode.visual, .markdown])
        private func keyRulesActInBothModesOnTyping(_ mode: NoteOpenMode) {
            #expect(EditRuleGate(mode: mode).decision(for: .typing).appliesKeyRules)
        }

        @Test(arguments: [NoteOpenMode.visual, .markdown])
        private func keyRulesStandAsideWhenThePairRulesChangeTheEdit(_ mode: NoteOpenMode) {
            let circumstances = EditRuleGate.Circumstances(pairRulesChangeEdit: true)
            let decision = EditRuleGate(mode: mode).decision(for: .typing, circumstances: circumstances)

            #expect(!decision.appliesKeyRules)
            #expect(decision.appliesPairRules == (mode == .visual))
        }

        @Test(arguments: [EditKind.delete, .cut, .paste])
        private func otherKindsHaveNoKeyRules(_ kind: EditKind) {
            #expect(!EditRuleGate(mode: .visual).decision(for: kind).appliesKeyRules)
        }

        @Test(arguments: [NoteOpenMode.visual, .markdown])
        private func formatCommandsActUnlessTextIsMarked(_ mode: NoteOpenMode) {
            let gate = EditRuleGate(mode: mode)

            #expect(gate.allowsFormatCommands())
            #expect(!gate.allowsFormatCommands(circumstances: EditRuleGate.Circumstances(hasMarkedText: true)))
            #expect(gate.allowsFormatCommands(circumstances: EditRuleGate.Circumstances(isUndoingOrRedoing: true)))
        }
    }
#endif
