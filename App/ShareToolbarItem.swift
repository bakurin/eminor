import AppKit

// The toolbar's Share button: hands the editor's current text to the system share picker
@MainActor
final class ShareToolbarItem: NSObject, NSSharingServicePickerToolbarItemDelegate {
    let item = NSSharingServicePickerToolbarItem(itemIdentifier: PanelToolbar.shareIdentifier)
    // Read each time the picker asks, so it always shares the current text
    var text: (() -> String?)?

    override init() {
        super.init()
        let label = String(localized: "Share")
        item.delegate = self
        item.label = label
        item.toolTip = label
        item.visibilityPriority = .high
        // Enabled only by `setEnabled`: there is no text to share until the panel shows a note
        item.isEnabled = false
        item.autovalidates = false
    }

    func setEnabled(_ isEnabled: Bool) {
        item.isEnabled = isEnabled
    }

    func items(for pickerToolbarItem: NSSharingServicePickerToolbarItem) -> [Any] {
        text?().map { [$0] } ?? []
    }
}
