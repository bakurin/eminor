#if os(macOS)
    import EMinorCore

    /// What the editor does with a mouse-down.
    public enum EditorClick: Equatable, Sendable {
        /// Open the link at once
        case openLink(LinkSpan)
        /// Wait for the button to be released over the same checkbox, then toggle it
        case trackCheckbox(TaskCheckbox)
        /// Let the text view handle the click
        case passThrough

        /// Decides on a mouse-down given the checkbox and link under the pointer, if any.
        ///
        /// Command alone opens a link. A single click without modifiers on a checkbox is tracked, so a drag
        /// that starts on it still selects text. A double click does not track: its first click already toggled.
        public static func mouseDown(_ click: ClickEvent, checkbox: TaskCheckbox?, link: LinkSpan?) -> EditorClick {
            if click.modifiers == [.command], let link {
                return .openLink(link)
            }
            if click.modifiers.isEmpty, click.clickCount == 1, let checkbox {
                return .trackCheckbox(checkbox)
            }
            return .passThrough
        }

        /// Whether releasing the button over `checkbox` completes a click that started on `tracking`.
        public static func mouseUp(tracking: TaskCheckbox, checkbox: TaskCheckbox?) -> Bool {
            tracking == checkbox
        }
    }
#endif
