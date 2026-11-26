#if os(macOS)
    import AppKit
    import EMinorAppCore
    import EMinorCore
    import Testing

    struct ModifierFlagsMappingTests {
        private struct Case: Sendable {
            let flags: NSEvent.ModifierFlags
            let expected: Set<Shortcut.Modifier>
        }

        private static let cases: [Case] = [
            Case(flags: [], expected: []),
            Case(flags: .command, expected: [.command]),
            Case(flags: [.command, .shift], expected: [.command, .shift]),
            Case(flags: [.control, .option, .shift, .command], expected: [.control, .option, .shift, .command]),
            Case(flags: [.capsLock, .function, .numericPad], expected: []),
            Case(flags: [.option, .capsLock], expected: [.option]),
        ]

        @Test(arguments: cases)
        private func mapsHeldModifiers(_ testCase: Case) {
            #expect(Set<Shortcut.Modifier>(testCase.flags) == testCase.expected)
        }
    }
#endif
