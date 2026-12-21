#if os(macOS)
    import EMinorCore
    import Foundation

    /// Which formats the text at a selection already has, for the checked states of the Format submenu.
    ///
    /// It reads the styling the model holds, so it follows typing with the styling's delay. When the styling no
    /// longer describes the selection, nothing is checked.
    public struct FormatState: Equatable, Sendable {
        /// The commands whose format the whole selection, or the cursor's position, already has.
        public let commands: Set<FormatCommand>
        /// Whether the selection holds a task and every task in it is checked.
        public let isEveryTaskChecked: Bool

        /// Whether the styling describes the text near the selection. When it does not, `commands` is empty and
        /// `availableCommands` holds every command.
        public let isCurrent: Bool
        /// The commands the styling does not rule out at the selection. Where the styling cannot tell, a command
        /// stays in the set and may still turn out unavailable when it runs.
        public let availableCommands: Set<FormatCommand>

        /// A state with the given commands checked and, by default, every command available.
        public init(
            commands: Set<FormatCommand> = [],
            isEveryTaskChecked: Bool = false,
            isCurrent: Bool = false,
            availableCommands: Set<FormatCommand> = Set(FormatCommand.allCases)
        ) {
            self.commands = commands
            self.isEveryTaskChecked = isEveryTaskChecked
            self.isCurrent = isCurrent
            self.availableCommands = availableCommands
        }

        /// The state at `selection` of the text `model` describes.
        public init(selection: NSRange, model: VisualModel) {
            guard let markup = model.markupMatchingText(for: selection), let index = model.base?.index else {
                self.init()
                return
            }
            let nearby = Self.elements(near: selection, markup: markup, index: index)
            var commands: Set<FormatCommand> = []
            for (command, kinds) in Self.inlineCommands where Self.covers(selection, by: kinds, in: nearby) {
                commands.insert(command)
            }
            for (command, kinds) in Self.blockCommands where Self.covers(selection, by: kinds, in: nearby) {
                commands.insert(command)
            }
            let blocks = index.blockIndices(touching: selection, in: markup).map { markup.blocks[$0] }
            if Self.isInsideCodeBlock(selection, in: blocks) {
                commands.insert(.codeBlock)
            }
            self.init(
                commands: commands,
                isEveryTaskChecked: Self.isEveryTaskChecked(selection, in: nearby),
                isCurrent: true,
                availableCommands: Self.availableCommands(selection, blocks: blocks, nearby: nearby)
            )
        }

        // The elements that can matter for the selection: those touching it, widened by the line break that may
        // separate two elements of one format
        private static func elements(near selection: NSRange, markup: VisualMarkup, index: VisualMarkupIndex)
            -> [VisualElement]
        {
            let widened = NSRange(location: selection.location, length: selection.length + lineBreakGap)
            return index.elementIndices(touching: widened, in: markup).map { markup.elements[$0] }
        }

        private typealias Matcher = @Sendable (VisualElement.Kind) -> Bool

        private static let inlineCommands: [(FormatCommand, Matcher)] = [
            (.bold, { $0 == .strong }),
            (.italic, { $0 == .emphasis }),
            (.strikethrough, { $0 == .strikethrough }),
            (.inlineCode, { $0 == .inlineCode }),
            (
                .link,
                {
                    switch $0 {
                    case .link, .autolink, .referenceLink: true
                    default: false
                    }
                }
            ),
        ]

        private static let blockCommands: [(FormatCommand, Matcher)] = [
            (.heading1, { $0 == .heading(level: 1) || $0 == .setextHeading(level: 1) }),
            (.heading2, { $0 == .heading(level: 2) || $0 == .setextHeading(level: 2) }),
            (.heading3, { $0 == .heading(level: 3) || $0 == .setextHeading(level: 3) }),
            (
                .bulletedList,
                {
                    if case .bulletItem = $0 { true } else { false }
                }
            ),
            (
                .numberedList,
                {
                    if case .numberedItem = $0 { true } else { false }
                }
            ),
            (
                .taskList,
                {
                    if case .taskItem = $0 { true } else { false }
                }
            ),
            (
                .quote,
                {
                    if case .quoteLine = $0 { true } else { false }
                }
            ),
        ]

        // The elements of the kind, merged where they touch or only a line break lies between them, must cover the
        // selection; a cursor counts when it is in an element or at its edge
        private static func covers(_ selection: NSRange, by matches: Matcher, in elements: [VisualElement]) -> Bool {
            let ranges = elements.filter { matches($0.kind) }.map(\.range)
            guard !ranges.isEmpty else {
                return false
            }
            let end = NSMaxRange(selection)
            if selection.length == 0 {
                return ranges.contains { $0.location <= selection.location && selection.location <= NSMaxRange($0) }
            }
            var coveredEnd = selection.location
            var isCovering = false
            for range in ranges.sorted(by: { $0.location < $1.location }) {
                let gap = isCovering ? lineBreakGap : 0
                if range.location > coveredEnd + gap {
                    break
                }
                if NSMaxRange(range) > coveredEnd {
                    coveredEnd = NSMaxRange(range)
                    isCovering = true
                }
                if isCovering, coveredEnd >= end {
                    return true
                }
            }
            return false
        }

        private static let lineBreakGap = 2

        // Only what the styling can tell: a fenced block and a table block take their own commands, inline code
        // takes the block commands, and a selection reaching beyond one block, like all else, leaves every command
        private static func availableCommands(
            _ selection: NSRange,
            blocks: [VisualBlock],
            nearby: [VisualElement]
        ) -> Set<FormatCommand> {
            let everything = Set(FormatCommand.allCases)
            for block in blocks where contains(block, selection) {
                switch block.kind {
                case .code: return [.codeBlock]
                case .table: return [.quote]
                case .quote, .list: continue
                }
            }
            let isInsideInlineCode = nearby.contains { element in
                element.kind == .inlineCode && element.range.location < selection.location
                    && NSMaxRange(selection) < NSMaxRange(element.range)
            }
            if isInsideInlineCode {
                return everything.subtracting([.bold, .italic, .strikethrough, .link])
            }
            return everything
        }

        // A cursor at the end of a block's last line may be on the next line, so it counts as outside
        private static func contains(_ block: VisualBlock, _ selection: NSRange) -> Bool {
            guard let first = block.lineRanges.first, let last = block.lineRanges.last else {
                return false
            }
            let end = NSMaxRange(last)
            let isBeforeEnd = selection.length > 0 ? NSMaxRange(selection) <= end : selection.location < end
            return first.location <= selection.location && isBeforeEnd
        }

        private static func isInsideCodeBlock(_ selection: NSRange, in blocks: [VisualBlock]) -> Bool {
            blocks.contains { block in
                guard case .code = block.kind, let first = block.lineRanges.first, let last = block.lineRanges.last
                else {
                    return false
                }
                return first.location <= selection.location && NSMaxRange(selection) <= NSMaxRange(last)
            }
        }

        // A task that holds another task the selection touches is left out, because a command acts on the innermost
        private static func isEveryTaskChecked(_ selection: NSRange, in elements: [VisualElement]) -> Bool {
            var tasks: [(range: NSRange, isChecked: Bool)] = []
            for element in elements {
                guard case .taskItem(_, let checkbox) = element.kind else {
                    continue
                }
                let range = element.range
                let isTouched =
                    selection.length == 0
                    ? range.location <= selection.location && selection.location <= NSMaxRange(range)
                    : NSIntersectionRange(range, selection).length > 0
                if isTouched {
                    tasks.append((range, checkbox.isChecked))
                }
            }
            let innermost = tasks.filter { task in
                !tasks.contains { other in
                    other.range != task.range && NSLocationInRange(other.range.location, task.range)
                        && NSMaxRange(other.range) <= NSMaxRange(task.range)
                }
            }
            return !innermost.isEmpty && innermost.allSatisfy(\.isChecked)
        }
    }
#endif
