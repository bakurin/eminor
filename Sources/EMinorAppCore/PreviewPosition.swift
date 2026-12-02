#if os(macOS)
    import EMinorCore

    /// Maps positions between a note body and its preview at the granularity of leaf blocks, so the reading place
    /// survives a switch between Edit and Preview.
    ///
    /// A position inside a block maps to the start of the same block. A position that falls between blocks, or whose
    /// block vanished in an edit, maps to the nearest block before it; one before every block maps to the first.
    /// All offsets are UTF-16.
    public enum PreviewPosition {
        /// The display offset of the block that contains, or nearest precedes, `sourceOffset`.
        public static func displayOffset(forSourceOffset sourceOffset: Int, in document: PreviewDocument) -> Int {
            guard
                let block = document.blocks.last(where: { $0.sourceRange.location <= sourceOffset })
                    ?? document.blocks.first
            else {
                return 0
            }
            return block.displayRange.location
        }

        /// The source offset of the block that contains, or nearest precedes, `displayOffset`.
        public static func sourceOffset(forDisplayOffset displayOffset: Int, in document: PreviewDocument) -> Int {
            guard
                let block = document.blocks.last(where: { $0.displayRange.location <= displayOffset })
                    ?? document.blocks.first
            else {
                return 0
            }
            return block.sourceRange.location
        }
    }
#endif
