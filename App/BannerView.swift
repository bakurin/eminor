import AppKit

final class BannerView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton()
    private var action: (@MainActor () -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .small
        button.target = self
        button.action = #selector(buttonPressed)
        button.setContentHuggingPriority(.required, for: .horizontal)
        let stack = NSStackView(views: [label, button])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BannerView is created in code only")
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.25).cgColor
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    func show(message: String, buttonTitle: String? = nil, action: (@MainActor () -> Void)? = nil) {
        isHidden = false
        label.stringValue = message
        button.title = buttonTitle ?? ""
        button.isHidden = buttonTitle == nil
        self.action = action
        setAccessibilityLabel(message)
    }

    func hide() {
        isHidden = true
    }

    @objc private func buttonPressed() {
        action?()
    }
}
