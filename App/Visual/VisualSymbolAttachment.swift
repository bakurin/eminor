import AppKit
import EMinorCore

// The display-only attachments that stand in for the characters of a checkbox and an image, drawn at the size of the
// editor's font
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
    }

    let attachment: NSTextAttachment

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
        guard let image = symbolImage(name, label: label, pointSize: font.pointSize) else {
            return VisualSymbolAttachment(attachment: attachment)
        }
        attachment.image = image
        attachment.bounds = CGRect(
            x: 0,
            y: (font.capHeight - image.size.height) / 2,
            width: image.size.width,
            height: image.size.height
        )
        return VisualSymbolAttachment(attachment: attachment)
    }

    private static func symbolImage(_ name: String, label: String, pointSize: CGFloat) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(configuration)
    }
}
