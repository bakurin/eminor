import AppKit
import EMinorCore

// The display-only attachments that stand in for the characters of a checkbox and an image. The attachment is as wide
// as the image, so the caller pads the remaining width of a checkbox with kerning
struct VisualSymbolAttachment {
    enum Kind: Hashable {
        case uncheckedTask
        case checkedTask
        case image

        init?(_ symbol: VisualSymbol) {
            switch symbol {
            case .checkbox(let checkbox): self = checkbox.isChecked ? .checkedTask : .uncheckedTask
            case .image: self = .image
            case .grid: return nil
            }
        }

        var isTask: Bool { self != .image }
    }

    let attachment: NSTextAttachment
    // What the symbol's width falls short of the width it has to take
    let padding: CGFloat

    @MainActor
    static func make(_ kind: Kind, theme: EditorTheme) -> VisualSymbolAttachment {
        let font = (theme.baseAttributes[.font] as? NSFont) ?? .systemFont(ofSize: theme.pointSize)
        let (name, label): (String, String) =
            switch kind {
            case .uncheckedTask: ("square", String(localized: "Unchecked task"))
            case .checkedTask: ("checkmark.square.fill", String(localized: "Checked task"))
            case .image: ("photo", String(localized: "Image"))
            }
        let attachment = NSTextAttachment()
        guard var image = symbolImage(name, label: label, pointSize: font.pointSize) else {
            return VisualSymbolAttachment(attachment: attachment, padding: 0)
        }
        var padding: CGFloat = 0
        if kind.isTask {
            let width = checkboxWidth(theme: theme, font: font)
            if image.size.width > width,
                let scaled = symbolImage(
                    name,
                    label: label,
                    pointSize: font.pointSize * width / image.size.width
                )
            {
                image = scaled
            }
            padding = max(0, width - image.size.width)
        }
        attachment.image = image
        attachment.bounds = CGRect(
            x: 0,
            y: (font.capHeight - image.size.height) / 2,
            width: image.size.width,
            height: image.size.height
        )
        return VisualSymbolAttachment(attachment: attachment, padding: padding)
    }

    // The text of a task starts where the text of a bullet does, so the checkbox takes the width of the marker it
    // stands in for
    @MainActor
    private static func checkboxWidth(theme: EditorTheme, font: NSFont) -> CGFloat {
        let marker = ("-" as NSString).size(withAttributes: [.font: font]).width
        return max(marker, theme.pointSize * 0.6)
    }

    private static func symbolImage(_ name: String, label: String, pointSize: CGFloat) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(configuration)
    }
}
