#if os(macOS)
    import EMinorCore

    /// The pointer shape over text that a click may act on.
    public enum EditorPointer: Equatable, Sendable {
        /// The I-beam of editable or selectable text.
        case text
        /// The pointing hand of a click that would act now.
        case hand

        /// Decides the pointer from what a single click with `modifiers` would do over the checkbox and link under
        /// it, so the pointer and the click cannot disagree.
        public static func at(
            modifiers: Set<Shortcut.Modifier>,
            checkbox: TaskCheckbox?,
            link: LinkSpan?
        ) -> EditorPointer {
            let click = ClickEvent(clickCount: 1, modifiers: modifiers)
            switch EditorClick.mouseDown(click, checkbox: checkbox, link: link) {
            case .openLink, .trackCheckbox:
                return .hand
            case .passThrough:
                return .text
            }
        }

        /// The same decision for the character at `offset` of the text Visual draws, where the whole symbol of a task
        /// item is one target.
        public static func at(
            modifiers: Set<Shortcut.Modifier>,
            symbolAt offset: Int,
            in model: VisualModel,
            revealed: Set<VisualID> = [],
            link: LinkSpan?
        ) -> EditorPointer {
            at(
                modifiers: modifiers,
                checkbox: EditorClick.checkbox(hitting: offset, in: model, revealed: revealed),
                link: link
            )
        }
    }
#endif
