import AppKit
import EMinorAppCore
import EMinorCore

// What assistive apps read in Visual: the displayed text with its offset maps, built from the model on demand and
// kept until the text, the revealed set or the mode changes
@MainActor
final class VisualAccessibility {
    private struct Key: Equatable {
        let generation: Int
        let revealed: Set<VisualID>
        let isVisual: Bool
        let length: Int
    }

    private weak var coordinator: VisualEditorCoordinator?
    private let textView: NSTextView
    private var cached: (key: Key, index: AccessibleTextIndex)?

    init(coordinator: VisualEditorCoordinator, textView: NSTextView) {
        self.coordinator = coordinator
        self.textView = textView
    }

    // The index of the shown note; nil in Markdown, where the storage is what assistive apps read
    func index() -> AccessibleTextIndex? {
        guard let coordinator, coordinator.isVisual, let storage = textView.textStorage else {
            return nil
        }
        let isDrawable = coordinator.model.length == storage.length
        let key = Key(
            generation: coordinator.generation,
            revealed: coordinator.revealed,
            isVisual: isDrawable,
            length: storage.length
        )
        if let cached, cached.key == key {
            return cached.index
        }
        let text = AccessibleText(
            mode: isDrawable ? .visual : .markdown,
            model: coordinator.model,
            text: storage.string as NSString,
            revealed: coordinator.revealed
        )
        let index = AccessibleTextIndex(text: storage.string as NSString, accessibleText: text) { Self.label(for: $0) }
        cached = (key, index)
        return index
    }

    // The attributes assistive apps know, converted from the ones the display draws with
    func attributedString(for range: NSRange, in index: AccessibleTextIndex) -> NSAttributedString? {
        let value = index.value as NSString
        guard range.location >= 0, NSMaxRange(range) <= value.length, let storage = textView.textStorage else {
            return nil
        }
        let result = NSMutableAttributedString(string: value.substring(with: range))
        var position = range.location
        while position < NSMaxRange(range) {
            let line = index.line(containingValueOffset: position)
            let lineRange = index.valueRange(ofLine: line)
            let end = min(NSMaxRange(range), max(NSMaxRange(lineRange), position + 1))
            let source = min(index.storageOffset(forValue: position), max(storage.length - 1, 0))
            if source < storage.length {
                let attributes = Self.accessibilityAttributes(from: storage.attributes(at: source, effectiveRange: nil))
                result.addAttributes(
                    attributes,
                    range: NSRange(location: position - range.location, length: end - position)
                )
            }
            position = end
        }
        return result
    }

    // The grids drawn in the text view, which are its children
    func grids() -> [PreviewTableView] {
        coordinator?.displayedGrids() ?? []
    }

    static func label(for symbol: AccessibleText.Symbol) -> String? {
        switch symbol {
        case .checkbox(let isChecked):
            isChecked ? String(localized: "Checked task") : String(localized: "Unchecked task")
        case .image:
            String(localized: "Image")
        case .table:
            nil
        }
    }

    private static func accessibilityAttributes(
        from attributes: [NSAttributedString.Key: Any]
    ) -> [NSAttributedString.Key: Any] {
        var result: [NSAttributedString.Key: Any] = [:]
        if let font = attributes[.font] as? NSFont {
            result[.accessibilityFont] = [
                NSAccessibility.FontAttributeKey.fontName: font.fontName,
                NSAccessibility.FontAttributeKey.fontFamily: font.familyName ?? font.fontName,
                NSAccessibility.FontAttributeKey.fontSize: font.pointSize,
            ]
        }
        if let color = attributes[.foregroundColor] as? NSColor {
            result[.accessibilityForegroundColor] = color.cgColor
        }
        return result
    }
}
