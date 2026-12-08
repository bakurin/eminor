#if os(macOS)
    import CoreGraphics

    /// Chooses where printed pages start and end.
    public enum PrintPagination {
        /// Splits `0..<contentHeight` into consecutive pages of at most `pageHeight`.
        ///
        /// A page ends at the last of `breaks` that fits on it, so blocks are not cut. Only when no break fits, a
        /// block taller than a page, the page is cut at `pageHeight`. `breaks` may be unsorted and contain
        /// duplicates. Pages neither overlap nor leave gaps; empty content, or a height that is not a positive finite
        /// number, has no pages. Breaks that are not finite are ignored.
        public static func pageRanges(
            breaks: [CGFloat],
            contentHeight: CGFloat,
            pageHeight: CGFloat
        ) -> [Range<CGFloat>] {
            guard contentHeight > 0, contentHeight.isFinite, pageHeight > 0, pageHeight.isFinite else {
                return []
            }
            let sortedBreaks = Set(breaks.filter(\.isFinite)).sorted()
            var pages: [Range<CGFloat>] = []
            var start: CGFloat = 0
            while start < contentHeight {
                let limit = start + pageHeight
                let end: CGFloat
                if limit >= contentHeight {
                    end = contentHeight
                } else {
                    end = sortedBreaks.last { $0 > start && $0 <= limit } ?? limit
                }
                // A page height below the precision of `start` would never advance
                guard end > start else {
                    pages.append(start..<contentHeight)
                    break
                }
                pages.append(start..<end)
                start = end
            }
            return pages
        }
    }
#endif
