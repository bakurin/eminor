#if os(macOS)
    import EMinorCore
    import Foundation

    /// What the editor does with a mouse-down.
    public enum EditorClick: Equatable, Sendable {
        /// Open the link at once.
        case openLink(LinkSpan)
        /// Wait for the button to be released over the same checkbox, then toggle it.
        case trackCheckbox(TaskCheckbox)
        /// Let the text view handle the click.
        case passThrough

        /// The distance in points a pointer may move during a click without it becoming a drag.
        public static let dragTolerance = 3.0

        /// Decides on a mouse-down given the checkbox and link under the pointer, if any.
        ///
        /// Command alone opens a link. A single click without modifiers on a checkbox is tracked, so a drag
        /// that starts on it still selects text. A double click does not track: its first click already toggled.
        public static func mouseDown(
            _ click: ClickEvent,
            checkbox: TaskCheckbox?,
            link: LinkSpan?
        ) -> EditorClick {
            if click.modifiers == [.command], let link {
                return .openLink(link)
            }
            if click.modifiers.isEmpty, click.clickCount == 1, let checkbox {
                return .trackCheckbox(checkbox)
            }
            return .passThrough
        }

        /// Whether a click can act at all: a single click without modifiers, or Command alone.
        ///
        /// Callers skip the styling lookup for any other click.
        public static func canAct(_ click: ClickEvent) -> Bool {
            (click.clickCount == 1 && click.modifiers.isEmpty) || click.modifiers == [.command]
        }

        /// Whether a line of text may contain a checkbox, which lets a plain click skip styling the text when it
        /// cannot hit one.
        public static func mayContainCheckbox(line: String) -> Bool {
            TaskCheckbox.markers.contains { line.contains($0) }
        }

        /// The offsets to test against a character frame for a pointer whose nearest insertion point is
        /// `insertion`: the character after the insertion point and the one before it, within the text.
        public static func hitCandidates(insertion: Int, textLength: Int) -> [Int] {
            [insertion, insertion - 1].filter { $0 >= 0 && $0 < textLength }
        }

        /// Whether a pointer that moved by (`dx`, `dy`) points since the mouse-down is still a click rather than a
        /// drag.
        public static func isJitter(dx: Double, dy: Double, tolerance: Double = dragTolerance) -> Bool {
            (dx * dx + dy * dy).squareRoot() <= tolerance
        }

        // The hidden run behind a checkbox symbol is the rest of the item marker and `[ ]`; a number of nine digits
        // is the longest, 14 characters
        private static let maxHiddenRunBeforeSymbol = 16

        /// The checkbox that a click on the character at `offset` toggles in Visual, which draws a task item's bullet
        /// through `[ ]` as one symbol.
        ///
        /// Returns `nil` for any other character, and when an edit since the parse moved the symbol.
        public static func checkbox(
            hitting offset: Int,
            in model: VisualModel,
            revealed: Set<VisualID> = []
        ) -> TaskCheckbox? {
            var position = offset
            while position > 0, model.state(at: position, revealed: revealed) == .hidden,
                offset - position < maxHiddenRunBeforeSymbol
            {
                position -= 1
            }
            guard case let .replaced(.checkbox(checkbox)) = model.state(at: position, revealed: revealed) else {
                return nil
            }
            return checkbox
        }

        /// The source offset a click puts the cursor at when it lands on a character of a table's grid, given the
        /// cell under the pointer and the offset in that cell's displayed text.
        ///
        /// Returns `nil` when the character is not a grid or when an edit since the parse may have moved the table,
        /// so the caller styles the text first.
        public static func gridSourceOffset(
            hitting offset: Int,
            in model: VisualModel,
            cell: (row: Int, column: Int),
            displayedOffset: Int,
            body: String,
            revealed: Set<VisualID> = []
        ) -> Int? {
            guard case let .replaced(.grid(tableID)) = model.state(at: offset, revealed: revealed),
                let markup = model.markupMatchingText(for: NSRange(location: offset, length: 0)),
                let table = markup.tables.first(where: { $0.blockID == tableID })
            else {
                return nil
            }
            return table.sourceOffset(forDisplayed: displayedOffset, inCell: cell, body: body)
        }

        /// Whether releasing the button over `checkbox` completes a click that started on `tracking`.
        public static func mouseUp(tracking: TaskCheckbox, checkbox: TaskCheckbox?) -> Bool {
            tracking == checkbox
        }
    }
#endif
