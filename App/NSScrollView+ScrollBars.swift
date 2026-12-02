import AppKit

extension NSScrollView {
    func setHidesScrollBars(_ hidesScrollBars: Bool) {
        guard hasVerticalScroller == hidesScrollBars else {
            return
        }
        hasVerticalScroller = !hidesScrollBars
    }
}
