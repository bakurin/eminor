#if os(macOS)
    import EMinorCore
    import Foundation

    /// What lies under a point of the preview, found from a display offset.
    public struct PreviewHit: Equatable, Sendable {
        public let checkbox: TaskCheckbox?
        public let link: LinkSpan?

        public init(checkbox: TaskCheckbox?, link: LinkSpan?) {
            self.checkbox = checkbox
            self.link = link
        }

        /// The checkbox or link whose display range contains `displayOffset`; the end of a range is exclusive.
        ///
        /// The checkbox is the source checkbox, so it feeds `EditorClick` and `TaskCheckbox.toggle(in:)` as in Edit.
        public static func at(displayOffset: Int, in document: PreviewDocument) -> PreviewHit {
            let checkbox = document.checkboxes.first { $0.displayOffset == displayOffset }
            let link = document.links.first { NSLocationInRange(displayOffset, $0.range) }
            return PreviewHit(checkbox: checkbox?.source, link: link)
        }

        /// The edit that toggles `checkbox`, or `nil` when the preview is older than the text.
        ///
        /// A `nil` result means the caller must not edit: the document was rendered from another text generation,
        /// or the body no longer has a checkbox at the source range.
        public static func toggleEdit(
            for checkbox: TaskCheckbox,
            documentGeneration: Int,
            currentGeneration: Int,
            body: String
        ) -> TextEdit? {
            guard documentGeneration == currentGeneration else {
                return nil
            }
            return checkbox.toggle(in: body)
        }
    }
#endif
