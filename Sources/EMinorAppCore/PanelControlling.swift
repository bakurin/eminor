#if os(macOS)
    /// The notes panel as the control handler sees it.
    @MainActor
    public protocol PanelControlling: AnyObject {
        var isVisible: Bool { get }

        func show()
        func hide()
    }
#endif
