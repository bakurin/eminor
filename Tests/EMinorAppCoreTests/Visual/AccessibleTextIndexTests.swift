#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct AccessibleTextIndexTests {
        private func index(_ body: String, mode: NoteOpenMode = .visual) -> AccessibleTextIndex {
            let edited = EditedText(body)
            let text = AccessibleText(mode: mode, model: edited.model, text: NSString(string: body))
            return AccessibleTextIndex(text: NSString(string: body), accessibleText: text) { symbol in
                switch symbol {
                case .checkbox(let isChecked): isChecked ? "Checked task" : "Unchecked task"
                case .image: "Image"
                case .table: nil
                }
            }
        }

        @Test
        func valueJoinsTheDisplayedLines() {
            let result = index("# Title\na **b**\n- one\n")
            expectSameBytes(result.value, "Title\na b\n\u{2022} one\n")
            #expect(result.lineCount == 3)
        }

        @Test
        func symbolsReadAsTheirLabels() {
            let result = index("- [ ] todo\n\nsee ![alt](a.png) end\n")
            expectSameBytes(result.value, "Unchecked task todo\n\nsee Imagealt end\n")
        }

        @Test
        func aTableStaysOnePlaceholderCharacter() {
            let result = index("| a | b |\n|---|---|\n| 1 | 2 |\n\nafter\n")
            #expect(result.value.hasPrefix("\u{FFFC}"))
        }

        @Test
        func markdownReadsTheStorage() {
            let body = "a **b**\n- [ ] x\n"
            let result = index(body, mode: .markdown)
            expectSameBytes(result.value, body)
            #expect(result.valueOffset(forStorage: 5) == 5)
            #expect(result.storageOffset(forValue: 5) == 5)
        }

        @Test
        func offsetsMapPastHiddenMarkers() {
            let result = index("a **bold** b\nnext\n")
            #expect(result.valueOffset(forStorage: 4) == 2)
            #expect(result.valueOffset(forStorage: 8) == 6)
            #expect(result.storageOffset(forValue: 2) == 2)
            #expect(result.storageOffset(forValue: 6) == 8)
            #expect(result.valueOffset(forStorage: 13) == 9)
        }

        @Test
        func offsetsMapAcrossALabel() {
            let body = "- [ ] todo\nnext\n"
            let result = index(body)
            let afterSymbol = result.valueOffset(forStorage: 6)
            #expect(afterSymbol == "Unchecked task ".utf16.count)
            #expect(result.valueOffset(forStorage: 11) == "Unchecked task todo\n".utf16.count)
            #expect(result.storageOffset(forValue: 3) == 0)
            #expect(result.storageOffset(forValue: afterSymbol) == 6)
        }

        @Test
        func linesCoverTheValueInOrder() {
            let result = index("# T\n\n- [ ] a\n\ntext **b**\nlast")
            var position = 0
            for line in 0..<result.lineCount {
                let range = result.valueRange(ofLine: line)
                #expect(range.location == position)
                #expect(result.line(containingValueOffset: range.location) == line)
                position = NSMaxRange(range)
            }
            #expect(position == result.count)
            #expect(result.line(containingValueOffset: result.count) == result.lineCount - 1)
        }

        @Test
        func rangesMapBothWays() {
            let result = index("a **bold** b\n")
            let value = result.valueRange(forStorage: NSRange(location: 2, length: 8))
            #expect(value == NSRange(location: 2, length: 4))
            #expect(result.storageRange(forValue: NSRange(location: 2, length: 4)) == NSRange(location: 2, length: 6))
        }

        @Test
        func anEmptyNoteIsOneEmptyLine() {
            let result = index("")
            #expect(result.value.isEmpty)
            #expect(result.lineCount == 1)
            #expect(result.valueOffset(forStorage: 0) == 0)
            #expect(result.storageOffset(forValue: 0) == 0)
        }
    }
#endif
