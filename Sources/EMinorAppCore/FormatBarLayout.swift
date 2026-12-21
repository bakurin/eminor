#if os(macOS)
    import CoreGraphics

    /// How many of the format bar's buttons fit in a width.
    public enum FormatBarLayout {
        /// The number of leading buttons to show: all when they fit, otherwise as many as fit beside the overflow
        /// button.
        public static func visibleCount(
            buttonWidths: [CGFloat],
            spacing: CGFloat,
            overflowWidth: CGFloat,
            available: CGFloat
        ) -> Int {
            let total = buttonWidths.reduce(0, +) + spacing * CGFloat(max(buttonWidths.count - 1, 0))
            if total <= available {
                return buttonWidths.count
            }
            var used = overflowWidth
            var count = 0
            for width in buttonWidths {
                used += width + spacing
                guard used <= available else {
                    break
                }
                count += 1
            }
            return count
        }
    }
#endif
