#if os(macOS)
    import EMinorCore
    import Foundation

    @testable import EMinorAppCore

    // A text and the model that follows it, with the history of the text per generation so a test can hand the model
    // the parse of any generation
    struct EditedText {
        private(set) var text: String
        var model: VisualModel
        private(set) var history: [Int: String]

        // The model starts on the styling of `text` at generation 0
        init(_ text: String) {
            self.text = text
            model = VisualModel(generation: 0)
            model.install(MarkdownStyler().style(text), forGeneration: 0)
            history = [0: text]
        }

        var length: Int { text.utf16.count }

        mutating func replace(_ range: NSRange, with replacement: String) {
            var units = Array(text.utf16)
            let inserted = Array(replacement.utf16)
            units.replaceSubrange(range.location..<NSMaxRange(range), with: inserted)
            text = String(decoding: units, as: UTF16.self)
            model.textDidChange(
                editedRange: NSRange(location: range.location, length: inserted.count),
                changeInLength: inserted.count - range.length,
                newLength: units.count
            )
            history[model.generation] = text
        }

        mutating func insert(_ string: String, at offset: Int) {
            replace(NSRange(location: offset, length: 0), with: string)
        }

        mutating func delete(_ range: NSRange) {
            replace(range, with: "")
        }

        // Hands the model the parse of the text as it was at a generation
        @discardableResult
        mutating func land(generation: Int? = nil) -> Bool {
            let target = generation ?? model.generation
            guard let parsed = history[target] else {
                return false
            }
            return model.accept(MarkdownStyler().style(parsed), generation: target)
        }
    }
#endif
