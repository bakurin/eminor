import Foundation

/// The identity of a block or an element of a note's markup.
///
/// An identity holds neither a length nor a position, so typing, `Return` or deleting inside a block keeps it. It is
/// the kind and the ordinal among its siblings: a block's among the blocks of its class, an element's among the
/// elements of its container.
public enum VisualID: Hashable, Sendable {
    /// The classes of blocks that have an identity.
    public enum BlockClass: Hashable, Sendable {
        case code
        case table
        case quote
        case list
    }

    case block(BlockClass, ordinal: Int)
    case topLevelElement(ordinal: Int)
    case element(inBlock: BlockClass, blockOrdinal: Int, ordinal: Int)
}
