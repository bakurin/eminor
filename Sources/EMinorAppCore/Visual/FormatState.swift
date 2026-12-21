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

        /// A state with the given commands checked.
        public init(commands: Set<FormatCommand> = [], isEveryTaskChecked: Bool = false) {
            self.commands = commands
            self.isEveryTaskChecked = isEveryTaskChecked
        }

        /// The state at `selection` of the text `model` describes.
        public init(selection: NSRange, model: VisualModel) {
            guard let markup = model.markupMatchingText(for: selection) else {
                self.init()
                return
            }
            var commands: Set<FormatCommand> = []
            for (command, kinds) in Self.inlineCommands where Self.covers(selection, by: kinds, in: markup) {
                commands.insert(command)
            }
            for (command, kinds) in Self.blockCommands where Self.covers(selection, by: kinds, in: markup) {
                commands.insert(command)
            }
            if Self.isInsideCodeBlock(selection, in: markup) {
                commands.insert(.codeBlock)
            }
            self.init(commands: commands, isEveryTaskChecked: Self.isEveryTaskChecked(selection, in: markup))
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
        private static func covers(_ selection: NSRange, by matches: Matcher, in markup: VisualMarkup) -> Bool {
            let ranges = markup.elements.filter { matches($0.kind) }.map(\.range)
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

        private static func isInsideCodeBlock(_ selection: NSRange, in markup: VisualMarkup) -> Bool {
            markup.blocks.contains { block in
                guard case .code = block.kind, let first = block.lineRanges.first, let last = block.lineRanges.last
                else {
                    return false
                }
                return first.location <= selection.location && NSMaxRange(selection) <= NSMaxRange(last)
            }
        }

        // A task that holds another task the selection touches is left out, because a command acts on the innermost
        private static func isEveryTaskChecked(_ selection: NSRange, in markup: VisualMarkup) -> Bool {
            var tasks: [(range: NSRange, isChecked: Bool)] = []
            for element in markup.elements {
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
