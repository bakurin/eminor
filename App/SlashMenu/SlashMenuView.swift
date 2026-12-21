import AppKit

/// The rows of the slash menu: titles with their shortcuts, the selected row highlighted and scrolled into view
@MainActor
final class SlashMenuView: NSView {
    struct Row: Equatable {
        let title: String
        let shortcut: String?
    }

    private static let rowHeight: CGFloat = 24
    private static let verticalInset: CGFloat = 4
    private static let width: CGFloat = 240
    private static let maxVisibleRows = 8
    private static let cornerRadius: CGFloat = 8
    private static let topRect = NSRect(x: 0, y: 0, width: 1, height: 1)

    var onChoose: (@MainActor (Int) -> Void)?
    private let effectView = NSVisualEffectView()
    private let scrollView = NSScrollView()
    private let listView = FlippedView()
    private var rowViews: [SlashMenuRowView] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        effectView.material = .menu
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = Self.cornerRadius
        effectView.layer?.masksToBounds = true
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.documentView = listView
        addSubview(effectView)
        addSubview(scrollView)
        setAccessibilityRole(.list)
        setAccessibilityLabel(String(localized: "Slash commands"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SlashMenuView is created in code only")
    }

    override func layout() {
        super.layout()
        effectView.frame = bounds
        scrollView.frame = bounds.insetBy(dx: 0, dy: Self.verticalInset)
        listView.frame.size.width = scrollView.bounds.width
        for (index, row) in rowViews.enumerated() {
            row.frame = NSRect(
                x: 0,
                y: CGFloat(index) * Self.rowHeight,
                width: scrollView.bounds.width,
                height: Self.rowHeight
            )
        }
    }

    func size(forRowCount count: Int) -> NSSize {
        let visible = CGFloat(min(max(count, 1), Self.maxVisibleRows))
        return NSSize(width: Self.width, height: visible * Self.rowHeight + 2 * Self.verticalInset)
    }

    func update(rows: [Row], selectedIndex: Int?) {
        if rowViews.map(\.row) != rows {
            for view in rowViews {
                view.removeFromSuperview()
            }
            rowViews = rows.enumerated().map { index, row in
                let view = SlashMenuRowView(row: row)
                view.onClick = { [weak self] in self?.onChoose?(index) }
                listView.addSubview(view)
                return view
            }
            listView.frame.size.height = CGFloat(rows.count) * Self.rowHeight
        }
        for (index, view) in rowViews.enumerated() {
            view.isSelected = index == selectedIndex
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
        if let selectedIndex, rowViews.indices.contains(selectedIndex) {
            listView.scrollToVisible(rowViews[selectedIndex].frame)
        } else {
            listView.scrollToVisible(Self.topRect)
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class SlashMenuRowView: NSView {
    private static let inset: CGFloat = 12
    private static let shortcutWidth: CGFloat = 56
    private static let gap: CGFloat = 4
    private static let highlightInset: CGFloat = 4
    private static let highlightRadius: CGFloat = 5

    let row: SlashMenuView.Row
    var onClick: (() -> Void)?
    var isSelected = false {
        didSet {
            guard isSelected != oldValue else {
                return
            }
            updateColors()
            setAccessibilitySelected(isSelected)
            needsDisplay = true
        }
    }
    private let titleField = NSTextField(labelWithString: "")
    private let shortcutField = NSTextField(labelWithString: "")

    init(row: SlashMenuView.Row) {
        self.row = row
        super.init(frame: .zero)
        titleField.stringValue = row.title
        titleField.font = .systemFont(ofSize: NSFont.systemFontSize)
        titleField.lineBreakMode = .byTruncatingTail
        shortcutField.stringValue = row.shortcut ?? ""
        shortcutField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        shortcutField.alignment = .right
        addSubview(titleField)
        addSubview(shortcutField)
        updateColors()
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
        setAccessibilityLabel(row.title)
        setAccessibilitySelected(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SlashMenuRowView is created in code only")
    }

    override var isFlipped: Bool { true }

    // A click chooses at once, even when the menu's window is not the one the click would normally activate
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func layout() {
        super.layout()
        let inset = Self.inset
        let height = titleField.intrinsicContentSize.height
        let originY = (bounds.height - height) / 2
        shortcutField.frame = NSRect(
            x: bounds.width - inset - Self.shortcutWidth,
            y: originY,
            width: Self.shortcutWidth,
            height: height
        )
        titleField.frame = NSRect(
            x: inset,
            y: originY,
            width: max(0, shortcutField.frame.minX - inset - Self.gap),
            height: height
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isSelected else {
            return
        }
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(
            roundedRect: bounds.insetBy(dx: Self.highlightInset, dy: 0),
            xRadius: Self.highlightRadius,
            yRadius: Self.highlightRadius
        ).fill()
    }

    private func updateColors() {
        titleField.textColor = isSelected ? .selectedMenuItemTextColor : .labelColor
        shortcutField.textColor = isSelected ? .selectedMenuItemTextColor : .secondaryLabelColor
    }
}
