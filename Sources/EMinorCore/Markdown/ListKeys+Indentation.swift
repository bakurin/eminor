import Foundation

extension ListKeys {
    /// `Tab` in a list item: the item and its children nest under the previous item of the same level, at that item's
    /// text column. A selection over several items moves them all. The result has no edits when there is nothing to
    /// nest under, so no tab is typed. `nil` outside lists and inside code.
    public static func indent(selection: NSRange, body: String) -> EditResult? {
        guard var mover = ItemMover(selection: selection, body: body, direction: .indent) else {
            return nil
        }
        return mover.result()
    }

    /// `⇧Tab` in a list item: the item and its children move out to the column of the item they were nested under.
    /// The result has no edits at the top level. `nil` outside lists and inside code.
    public static func outdent(selection: NSRange, body: String) -> EditResult? {
        guard var mover = ItemMover(selection: selection, body: body, direction: .outdent) else {
            return nil
        }
        return mover.result()
    }

    // The nearest item above that is shallower, in the same list and quote
    static func parent(of itemIndex: Int, in document: LineStructure.Document) -> Int? {
        let line = document.lines[itemIndex]
        guard let item = line.keyItem else {
            return nil
        }
        let quoteLevel = line.prefix.quoteLevel
        var index = itemIndex - 1
        while index >= 0, document.lines[index].listID == line.listID, document.lines[index].isInList {
            let other = document.lines[index]
            if !other.role.isLiteral, let candidate = other.keyItem, other.prefix.quoteLevel == quoteLevel,
                candidate.indentColumns < item.indentColumns
            {
                return index
            }
            index -= 1
        }
        return nil
    }
}
