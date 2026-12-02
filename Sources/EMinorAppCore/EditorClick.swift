#if os(macOS)
    import EMinorCore

    /// What the editor does with a mouse-down.
    public enum EditorClick: Equatable, Sendable {
        /// Open the link at once.
        case openLink(LinkSpan)
        /// Wait for the button to be released over the same checkbox, then toggle it.
        case trackCheckbox(TaskCheckbox)
        /// Wait for the button to be released over the same link, then open it.
        case trackLink(LinkSpan)
        /// Let the text view handle the click.
        case passThrough

        /// The distance in points a pointer may move during a click without it becoming a drag.
        public static let dragTolerance = 3.0

        /// Decides on a mouse-down given the checkbox and link under the pointer, if any.
        ///
        /// Command alone opens a link. A single click without modifiers on a checkbox is tracked, so a drag
        /// that starts on it still selects text. A double click does not track: its first click already toggled.
        /// With `opensLinksOnPlainClick`, a single click without modifiers on a link is tracked the same way.
        public static func mouseDown(
            _ click: ClickEvent,
            checkbox: TaskCheckbox?,
            link: LinkSpan?,
            opensLinksOnPlainClick: Bool = false
        ) -> EditorClick {
            if click.modifiers == [.command], let link {
                return .openLink(link)
            }
            if click.modifiers.isEmpty, click.clickCount == 1, let checkbox {
                return .trackCheckbox(checkbox)
            }
            if opensLinksOnPlainClick, click.modifiers.isEmpty, click.clickCount == 1, let link {
                return .trackLink(link)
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

        /// Whether releasing the button over `checkbox` completes a click that started on `tracking`.
        public static func mouseUp(tracking: TaskCheckbox, checkbox: TaskCheckbox?) -> Bool {
            tracking == checkbox
        }

        /// Whether releasing the button over `link` completes a click that started on `tracking`.
        public static func mouseUp(trackingLink tracking: LinkSpan, link: LinkSpan?) -> Bool {
            tracking == link
        }
    }
#endif
