import Foundation

extension Formatting {
    /// The inline commands, which find the formatted element around the selection with a bounded local parse.
    struct InlineFormatter {
        enum Unit {
            static let space = UInt16(UInt8(ascii: " "))
            static let tab = UInt16(UInt8(ascii: "\t"))
            static let backtick = UInt16(UInt8(ascii: "`"))
            static let openBracket = UInt16(UInt8(ascii: "["))
            static let closeBracket = UInt16(UInt8(ascii: "]"))
            static let openParenthesis = UInt16(UInt8(ascii: "("))
            static let closeParenthesis = UInt16(UInt8(ascii: ")"))
            static let openAngle = UInt16(UInt8(ascii: "<"))
            static let closeAngle = UInt16(UInt8(ascii: ">"))
        }

        typealias Info = LineStructure.LineInfo

        struct Span {
            var lower: Int
            var upper: Int

            func contains(_ range: NSRange) -> Bool {
                lower <= range.location && NSMaxRange(range) <= upper
            }

            func overlaps(_ range: NSRange) -> Bool {
                range.location < upper && lower < NSMaxRange(range)
            }

            mutating func formUnion(_ range: NSRange) {
                lower = min(lower, range.location)
                upper = max(upper, NSMaxRange(range))
            }
        }

        private let body: String
        let selection: NSRange
        let units: [UInt16]

        init(body: String, selection: NSRange) {
            self.body = body
            self.selection = selection
            self.units = Array(body.utf16)
        }

        func apply(_ command: FormatCommand) -> Outcome {
            guard let elements = LocalInlineStructure.elements(around: selection, body: body) else {
                return .unavailable
            }
            let upper = NSMaxRange(selection)
            let document = LineStructure.scan(body, through: selection.length > 0 ? upper - 1 : upper)
            let spans = segments(in: document)
            guard let spans, !spans.isEmpty else {
                return .unavailable
            }
            if command != .inlineCode, isInsideCodeSpan(spans, elements) {
                return .unavailable
            }
            if command == .link {
                return link(spans, elements)
            }
            guard let style = Style(command) else {
                return .unavailable
            }
            if selection.length == 0 {
                return cursor(at: spans[0].lower, style, elements)
            }
            return wrap(spans, style, elements)
        }

        struct Style {
            let kind: VisualElement.Kind
            let marker: String
            let isCode: Bool

            init?(_ command: FormatCommand) {
                switch command {
                case .bold:
                    self.init(.strong, "**")
                case .italic:
                    self.init(.emphasis, "*")
                case .strikethrough:
                    self.init(.strikethrough, "~~")
                case .inlineCode:
                    self.init(.inlineCode, "`")
                default:
                    return nil
                }
            }

            private init(_ kind: VisualElement.Kind, _ marker: String) {
                self.kind = kind
                self.marker = marker
                self.isCode = kind == .inlineCode
            }
        }

        static func isLinkLike(_ kind: VisualElement.Kind) -> Bool {
            switch kind {
            case .link, .referenceLink, .autolink, .image:
                true
            default:
                false
            }
        }

        // The text of each selected line the command can format: after the block markers, without the blanks at the
        // ends. For a caret, one empty span at its position, moved out of block markers. `nil` where the command
        // has nothing to act on.
        private func segments(in document: LineStructure.Document) -> [Span]? {
            let upper = NSMaxRange(selection)
            guard let first = document.lineIndex(containing: selection.location) else {
                return selection.length == 0 ? [Span(lower: selection.location, upper: selection.location)] : nil
            }
            if selection.length == 0 {
                let line = document.lines[first]
                guard isFormattable(line) else {
                    return nil
                }
                let start = max(selection.location, textStart(of: line))
                return [Span(lower: start, upper: start)]
            }
            guard let last = document.lineIndex(containing: upper - 1), first <= last else {
                return nil
            }
            var spans: [Span] = []
            for line in document.lines[first...last] where isFormattable(line) {
                var lower = max(selection.location, textStart(of: line))
                var end = min(upper, line.contentEnd)
                while lower < end, isBlank(units[lower]) {
                    lower += 1
                }
                while end > lower, isBlank(units[end - 1]) {
                    end -= 1
                }
                if lower < end {
                    spans.append(Span(lower: lower, upper: end))
                }
            }
            return spans
        }

        private func isFormattable(_ line: Info) -> Bool {
            switch line.role {
            case .blank:
                selection.length == 0
            case .thematicBreak, .setextUnderline, .definition:
                false
            default:
                !line.role.isLiteral && !line.role.isTable
            }
        }

        private func textStart(of line: Info) -> Int {
            var offset = line.prefix.contentStart
            if let item = line.prefix.item {
                offset = item.checkbox?.upperBound ?? item.textStart
            } else if let heading = line.prefix.heading {
                offset = heading.markerRange.upperBound
            }
            var position = min(line.start + offset, line.contentEnd)
            while position < line.contentEnd, isBlank(units[position]) {
                position += 1
            }
            return position
        }

        func isBlank(_ unit: UInt16) -> Bool {
            unit == Unit.space || unit == Unit.tab
        }

        // Inside inline code, other formats do not apply: the markers would be literal text
        private func isInsideCodeSpan(_ spans: [Span], _ elements: [VisualElement]) -> Bool {
            elements.contains { element in
                element.kind == .inlineCode
                    && spans.allSatisfy { element.range.location < $0.lower && $0.upper < NSMaxRange(element.range) }
            }
        }

        private func cursor(at position: Int, _ style: Style, _ elements: [VisualElement]) -> Outcome {
            let containing =
                elements
                .filter { $0.kind == style.kind && $0.range.location <= position && position <= NSMaxRange($0.range) }
                .min { $0.range.length < $1.range.length }
            if let containing {
                let changes = removals(of: containing, style).map { Change($0, "") }
                return .edit(Formatting.result(changes, selection: NSRange(location: position, length: 0)))
            }
            let length = style.marker.utf16.count
            if isEmptyPair(at: position, style) {
                let before = NSRange(location: position - length, length: length)
                let after = NSRange(location: position, length: length)
                let changes = [Change(before, ""), Change(after, "")]
                return .edit(Formatting.result(changes, selection: NSRange(location: position, length: 0)))
            }
            let edit = TextEdit(
                range: NSRange(location: position, length: 0),
                replacement: style.marker + style.marker
            )
            return .edit(EditResult(edits: [edit], selection: NSRange(location: position + length, length: 0)))
        }

        private func isEmptyPair(at position: Int, _ style: Style) -> Bool {
            let marker = Array(style.marker.utf16)
            let length = marker.count
            guard position >= length, position + length <= units.count,
                Array(units[position - length..<position]) == marker,
                Array(units[position..<position + length]) == marker
            else {
                return false
            }
            // `**‸**` is an empty bold pair, not an empty italic one around a caret
            let outsideBefore = position - length - 1
            let outsideAfter = position + length
            return !(outsideBefore >= 0 && units[outsideBefore] == marker[0])
                && !(outsideAfter < units.count && units[outsideAfter] == marker[0])
        }

        private func wrap(_ segments: [Span], _ style: Style, _ elements: [VisualElement]) -> Outcome {
            let touching = elements.filter { element in
                element.kind == style.kind && segments.contains { $0.overlaps(element.range) }
            }
            if isCovered(segments, by: touching) {
                let changes = touching.flatMap { removals(of: $0, style) }.map { Change($0, "") }
                return .edit(Formatting.result(changes, selection: selection))
            }
            var spans: [Span] = []
            var removed: [VisualElement] = []
            for segment in segments {
                var span = segment
                extend(&span, style, elements, removed: &removed)
                if let previous = spans.last, previous.upper >= span.lower {
                    spans[spans.count - 1].formUnion(NSRange(location: span.lower, length: span.upper - span.lower))
                } else {
                    spans.append(span)
                }
            }
            if !style.isCode, !spans.allSatisfy(isEmphasisValid) {
                return .unavailable
            }
            var changes: [Change] = []
            for span in spans {
                let text = String(decoding: units[span.lower..<span.upper], as: UTF16.self)
                let (open, close) = markers(around: text, style)
                changes.append(Change(NSRange(location: span.lower, length: 0), open))
                changes.append(Change(NSRange(location: span.upper, length: 0), close, isTrailing: true))
            }
            var seen: [NSRange] = []
            for element in removed {
                for range in removals(of: element, style) where !seen.contains(range) {
                    seen.append(range)
                    changes.append(Change(range, ""))
                }
            }
            return .edit(Formatting.result(changes, selection: selection))
        }

        // The new markers only form emphasis when the delimiter runs are flanking: punctuation at the edge of the
        // text next to a letter or digit outside it would leave the markers as literal text
        private func isEmphasisValid(_ span: Span) -> Bool {
            guard span.lower < span.upper else {
                return true
            }
            let first = units[span.lower]
            let last = units[span.upper - 1]
            if Self.isWhitespace(first) || Self.isWhitespace(last) {
                return false
            }
            if Self.isPunctuation(first), span.lower > 0 {
                let before = units[span.lower - 1]
                if !Self.isWhitespace(before), !Self.isPunctuation(before), !Self.isSurrogate(before) {
                    return false
                }
            }
            if Self.isPunctuation(last), span.upper < units.count {
                let after = units[span.upper]
                if !Self.isWhitespace(after), !Self.isPunctuation(after), !Self.isSurrogate(after) {
                    return false
                }
            }
            return true
        }

        private static func isSurrogate(_ unit: UInt16) -> Bool {
            UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit)
        }

        private static func isWhitespace(_ unit: UInt16) -> Bool {
            guard let scalar = Unicode.Scalar(unit) else {
                return false
            }
            return scalar.properties.isWhitespace
        }

        private static func isPunctuation(_ unit: UInt16) -> Bool {
            guard let scalar = Unicode.Scalar(unit) else {
                return false
            }
            switch scalar.properties.generalCategory {
            case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
                .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
                return true
            default:
                return false
            }
        }

        private func isCovered(_ segments: [Span], by elements: [VisualElement]) -> Bool {
            let ranges = elements.map(\.range).sorted { $0.location < $1.location }
            return segments.allSatisfy { segment in
                var position = segment.lower
                for range in ranges where range.location <= position {
                    position = max(position, NSMaxRange(range))
                }
                return position >= segment.upper
            }
        }

        // Grows the span over every element it only partly covers, so the new markers nest properly, and over the
        // elements of its own format, whose markers go
        func extend(
            _ span: inout Span,
            _ style: Style,
            _ elements: [VisualElement],
            removed: inout [VisualElement]
        ) {
            var changed = true
            while changed {
                changed = false
                for element in elements where span.overlaps(element.range) {
                    let isSameFormat = element.kind == style.kind
                    if isSameFormat, !removed.contains(element) {
                        removed.append(element)
                    }
                    guard !span.contains(element.range) else {
                        continue
                    }
                    let content = element.contentRange
                    let isInsideContent = content.location <= span.lower && span.upper <= NSMaxRange(content)
                    if isSameFormat || !isInsideContent {
                        span.formUnion(element.range)
                        changed = true
                    }
                }
            }
        }

        private func markers(around text: String, _ style: Style) -> (open: String, close: String) {
            guard style.isCode else {
                return (style.marker, style.marker)
            }
            var longest = 0
            var run = 0
            for character in text {
                run = character == "`" ? run + 1 : 0
                longest = max(longest, run)
            }
            let fence = String(repeating: "`", count: longest + 1)
            let needsPadding = text.hasPrefix("`") || text.hasSuffix("`")
            return needsPadding ? (fence + " ", " " + fence) : (fence, fence)
        }

        // The ranges that hold an element's markers, with the padding that code spans need around a backtick
        private func removals(of element: VisualElement, _ style: Style) -> [NSRange] {
            guard let opening = element.markerRanges.first, let closing = element.markerRanges.last,
                element.markerRanges.count >= 2
            else {
                return []
            }
            guard style.isCode else {
                return [opening, closing]
            }
            let content = element.contentRange
            let isPadded =
                content.length >= 3 && isBlank(units[content.location]) && isBlank(units[NSMaxRange(content) - 1])
                && (units[content.location + 1] == Unit.backtick || units[NSMaxRange(content) - 2] == Unit.backtick)
            guard isPadded else {
                return [opening, closing]
            }
            return [
                NSRange(location: opening.location, length: opening.length + 1),
                NSRange(location: closing.location - 1, length: closing.length + 1),
            ]
        }
    }
}
