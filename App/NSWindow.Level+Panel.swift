import AppKit

extension NSWindow.Level {
    static func panel(isAlwaysOnTop: Bool) -> NSWindow.Level {
        isAlwaysOnTop ? .floating : .normal
    }
}
