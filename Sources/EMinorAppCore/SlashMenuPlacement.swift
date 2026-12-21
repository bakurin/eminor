#if os(macOS)
    import CoreGraphics

    /// Where the slash menu's window goes.
    public enum SlashMenuPlacement {
        /// The menu's frame in screen coordinates (origin at the bottom left): below the anchor's line when the menu
        /// fits there, above it when it fits there, otherwise on the side with more room; then clamped into
        /// `visibleFrame`, so a menu larger than the frame keeps its top left corner visible.
        public static func frame(
            anchorRect: CGRect,
            menuSize: CGSize,
            visibleFrame: CGRect,
            gap: CGFloat
        ) -> CGRect {
            let roomBelow = anchorRect.minY - gap - visibleFrame.minY
            let roomAbove = visibleFrame.maxY - (anchorRect.maxY + gap)
            let fitsBelow = roomBelow >= menuSize.height
            let fitsAbove = roomAbove >= menuSize.height
            let isBelow = fitsBelow || (!fitsAbove && roomBelow >= roomAbove)
            let originY = isBelow ? anchorRect.minY - gap - menuSize.height : anchorRect.maxY + gap
            return CGRect(
                x: clamped(
                    anchorRect.minX,
                    size: menuSize.width,
                    low: visibleFrame.minX,
                    high: visibleFrame.maxX,
                    whenOversized: visibleFrame.minX
                ),
                y: clamped(
                    originY,
                    size: menuSize.height,
                    low: visibleFrame.minY,
                    high: visibleFrame.maxY,
                    whenOversized: visibleFrame.maxY - menuSize.height
                ),
                width: menuSize.width,
                height: menuSize.height
            )
        }

        // An oversized menu keeps its top left corner visible, where the first items are
        private static func clamped(
            _ origin: CGFloat,
            size: CGFloat,
            low: CGFloat,
            high: CGFloat,
            whenOversized: CGFloat
        ) -> CGFloat {
            if size >= high - low {
                return whenOversized
            }
            return min(max(origin, low), high - size)
        }
    }
#endif
