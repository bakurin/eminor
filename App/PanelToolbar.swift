import AppKit

/// The panel's compact toolbar; it keeps one height so the content below never moves
@MainActor
final class PanelToolbar: NSObject, NSToolbarDelegate {
    private static let identifierPrefix = "app.eminor.EMinor.toolbar"
    static let magnifierIdentifier = NSToolbarItem.Identifier("\(identifierPrefix).magnifier")
    static let searchIdentifier = NSToolbarItem.Identifier("\(identifierPrefix).search")
    static let shareIdentifier = NSToolbarItem.Identifier("\(identifierPrefix).share")
    static let actionsIdentifier = NSToolbarItem.Identifier("\(identifierPrefix).actions")
    let toolbar = NSToolbar(identifier: identifierPrefix)
    // The search sits at the trailing edge as in Finder; only one of the magnifier and the search field is shown. Share
    // and the actions button are adjacent so they share one glass shape; the space keeps that shape apart from the
    // magnifier's
    private static let identifiers: [NSToolbarItem.Identifier] = [
        .flexibleSpace, shareIdentifier, actionsIdentifier, .space, magnifierIdentifier, searchIdentifier,
    ]
    private let items: [NSToolbarItem.Identifier: NSToolbarItem]

    init(items: [NSToolbarItem]) {
        self.items = Dictionary(uniqueKeysWithValues: items.map { ($0.itemIdentifier, $0) })
        super.init()
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconOnly
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Self.identifiers
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Self.identifiers
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        items[itemIdentifier]
    }
}
