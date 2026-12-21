import AppKit
import EMinorCore

// The grids built for the shown note, kept so a table that collapses again or scrolls back into view does not build
// its cells again. A grid is reused only for the same identity and the same content; the least recently used is
// dropped beyond `limit`
@MainActor
final class VisualGridCache {
    private static let limit = 100

    private struct Entry {
        let content: PreviewTable
        let grid: PreviewTableView
        var lastUse: Int
    }

    private var entries: [VisualID: Entry] = [:]
    private var useCount = 0

    func grid(
        identity: VisualID,
        content: PreviewTable,
        make: @MainActor () -> PreviewTableView
    ) -> PreviewTableView {
        useCount += 1
        if var entry = entries[identity], entry.content == content {
            entry.lastUse = useCount
            entries[identity] = entry
            return entry.grid
        }
        let grid = make()
        entries[identity] = Entry(content: content, grid: grid, lastUse: useCount)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            entries.removeValue(forKey: oldest.key)
        }
        return grid
    }

    // The cached grid drawn at a point of `textView`, found by where it is on screen so a table whose identity
    // changed since it was drawn still answers
    func displayedGrid(at point: NSPoint, in textView: NSView) -> PreviewTableView? {
        entries.values.lazy.map(\.grid).first { grid in
            grid.window != nil && grid.bounds.contains(grid.convert(point, from: textView))
        }
    }

    // The grids that are on screen, from the top
    func displayedGrids() -> [PreviewTableView] {
        entries.values.map(\.grid).filter { $0.window != nil }.sorted { first, second in
            first.convert(first.bounds.origin, to: nil).y > second.convert(second.bounds.origin, to: nil).y
        }
    }

    func appearanceDidChange() {
        for entry in entries.values {
            entry.grid.appearanceDidChange()
        }
    }

    func removeAll() {
        entries.removeAll()
    }
}
