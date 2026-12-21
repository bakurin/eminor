#if os(macOS)
    import CoreGraphics
    import Foundation

    /// What the view's scroll position does when a block above or around the line the user is looking at changes
    /// height, so that line stays where it is on screen.
    ///
    /// Offsets are measured from the top of the note's content, so the view at the top of the note is at `0`.
    public enum ScrollCorrection {
        /// What made the block change height.
        public enum Cause: Equatable, Sendable {
            /// Typing or any other edit: the view scrolls the caret into view and nothing is corrected.
            case edit
            case cursor
            case mouse
            /// The other mode took over: the first visible line stays.
            case modeSwitch

            public init(_ cause: RevealState.Cause) {
                switch cause {
                case .edit: self = .edit
                case .cursor: self = .cursor
                case .mouse: self = .mouse
                }
            }
        }

        /// Where a changed block lies relative to the anchor, with the heights read after it was laid out.
        public enum Block: Equatable, Sendable {
            /// The block is entirely above the anchor.
            case aboveAnchor(heightBefore: CGFloat, heightAfter: CGFloat)
            /// The anchor is inside the block, at these distances from the block's top.
            case containingAnchor(anchorTopBefore: CGFloat, anchorTopAfter: CGFloat)
            /// The block is below the anchor, so nothing the anchor sits on moves.
            case belowAnchor
        }

        /// The scroll view's state after the change was laid out.
        public struct Geometry: Equatable, Sendable {
            /// The scroll offset now.
            public let offset: CGFloat
            /// The height of the text, without any edge room.
            public let contentHeight: CGFloat
            public let visibleHeight: CGFloat
            /// Blank room above the text and below it that earlier corrections added.
            public let topRoom: CGFloat
            public let bottomRoom: CGFloat

            public init(
                offset: CGFloat,
                contentHeight: CGFloat,
                visibleHeight: CGFloat,
                topRoom: CGFloat = 0,
                bottomRoom: CGFloat = 0
            ) {
                self.offset = offset
                self.contentHeight = contentHeight
                self.visibleHeight = visibleHeight
                self.topRoom = topRoom
                self.bottomRoom = bottomRoom
            }

            var minimumOffset: CGFloat { -topRoom }
            var maximumOffset: CGFloat { baseMaximumOffset + bottomRoom }
            var baseMaximumOffset: CGFloat { max(0, contentHeight - visibleHeight) }
        }

        /// What to apply to the scroll view.
        public struct Result: Equatable, Sendable {
            /// How far to move the scroll offset.
            public let scrollDelta: CGFloat
            public let topRoom: CGFloat
            public let bottomRoom: CGFloat
        }

        /// How far the anchor moved down the note because of the blocks' changes.
        public static func shift(of blocks: [Block]) -> CGFloat {
            blocks.reduce(0) { $0 + shift(of: $1) }
        }

        private static func shift(of block: Block) -> CGFloat {
            switch block {
            case .aboveAnchor(let before, let after):
                return after - before
            case .containingAnchor(let before, let after):
                return after - before
            case .belowAnchor:
                return 0
            }
        }

        /// The scroll to apply so the anchor stays where it was on screen. Where the scroll range cannot follow, at
        /// the top or the bottom of the note, edge room is added so it can.
        public static func correction(cause: Cause, blocks: [Block], geometry: Geometry) -> Result {
            let unchanged = Result(scrollDelta: 0, topRoom: geometry.topRoom, bottomRoom: geometry.bottomRoom)
            guard cause != .edit else {
                return unchanged
            }
            let delta = shift(of: blocks)
            let wanted = geometry.offset + delta
            var topRoom = geometry.topRoom
            var bottomRoom = geometry.bottomRoom
            if wanted > geometry.maximumOffset {
                bottomRoom += wanted - geometry.maximumOffset
            } else if wanted < geometry.minimumOffset {
                topRoom += geometry.minimumOffset - wanted
            } else if geometry.offset > geometry.maximumOffset {
                bottomRoom += geometry.offset - geometry.maximumOffset
            }
            return Result(scrollDelta: delta, topRoom: topRoom, bottomRoom: bottomRoom)
        }

        /// The edge room to keep once the view is at `offset`: room the view has scrolled away from is given back,
        /// never more than the offset needs, so giving it back does not move the text.
        public static func roomKept(atOffset offset: CGFloat, geometry: Geometry) -> (top: CGFloat, bottom: CGFloat) {
            let top = max(0, min(geometry.topRoom, -offset))
            let bottom = max(0, min(geometry.bottomRoom, offset - geometry.baseMaximumOffset))
            return (top, bottom)
        }
    }
#endif
