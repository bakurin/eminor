import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct VisualDisplayInvariantTests {
    private static func document(seed: UInt64) -> String {
        var generator = SeededGenerator(seed: seed)
        let count = Int.random(in: 1...40, using: &generator)
        var body = ""
        for _ in 0..<count {
            body += MarkdownStylerRobustnessTests.fragments.randomElement(using: &generator) ?? ""
        }
        return body
    }

    // Returns a description of the first broken invariant, or nil
    private func violation(in body: String) -> String? {
        let styling = MarkdownStyler().style(body)
        let display = styling.display
        let length = body.utf16.count
        let whole = NSRange(location: 0, length: length)

        let runs = display.runs(in: whole)
        var position = 0
        for run in runs {
            if run.range.location != position || run.range.length <= 0 {
                return "runs are not contiguous at \(position): \(run.range)"
            }
            position = NSMaxRange(run.range)
        }
        if position != length {
            return "runs end at \(position), not \(length)"
        }
        for run in runs {
            for offset in [run.range.location, NSMaxRange(run.range) - 1] where display.state(at: offset) != run.state {
                return "state at \(offset) differs from its run"
            }
            if case .replaced = run.state, run.range.length != 1 {
                return "a symbol run of \(run.range.length) units at \(run.range.location)"
            }
            if case .substituted = run.state, run.range.length != 1 {
                return "a substituted run of \(run.range.length) units at \(run.range.location)"
            }
        }

        var every: Set<VisualID> = Set(styling.visual.elements.map(\.id))
        every.formUnion(styling.visual.blocks.map(\.id))
        if display.runs(in: whole, revealed: every) != (length > 0 ? [.init(range: whole, state: .shown)] : []) {
            return "revealing everything does not show everything"
        }

        let rules = styling.visual.elements.filter { $0.kind == .thematicBreak }.map(\.range)
        for element in styling.visual.elements where !element.showsSource && element.contentRange.length > 0 {
            // A rule inside a quote or item is drawn as a line, so its characters are hidden
            if rules.contains(where: {
                NSIntersectionRange($0, element.contentRange).length == element.contentRange.length
            }) {
                continue
            }
            switch element.kind {
            case .thematicBreak, .image:
                continue
            default:
                break
            }
            let hasVisible = display.runs(in: element.contentRange).contains { run in
                switch run.state {
                case .shown, .substituted, .replaced:
                    true
                case .hidden, .leftOut, .collapsedLine:
                    false
                }
            }
            if !hasVisible {
                return "\(element.kind) at \(element.range) lost all its visible content"
            }
        }

        let start = display.visibleTextStart
        if start < 0 || start > length {
            return "visible text start \(start) is outside the body"
        }
        for range in styling.visual.sourceOnly {
            for run in display.runs(in: range) where run.state != .shown {
                return "source-only range \(range) is not shown"
            }
        }
        return structuralViolation(in: styling, body: body)
    }

    private func structuralViolation(in styling: MarkdownStyling, body: String) -> String? {
        let display = styling.display
        let length = body.utf16.count
        if display.utf16Length != length {
            return "display length \(display.utf16Length) differs from the body's \(length)"
        }
        for (previous, next) in zip(display.segments, display.segments.dropFirst())
        where NSMaxRange(previous.range) > next.range.location {
            return "segments \(previous.range) and \(next.range) overlap"
        }

        let elements = Dictionary(uniqueKeysWithValues: styling.visual.elements.map { ($0.id, $0) })
        let blocks = Dictionary(uniqueKeysWithValues: styling.visual.blocks.map { ($0.id, $0) })
        for segment in display.segments {
            if let element = elements[segment.owner] {
                if segment.state == .hidden,
                    !element.markerRanges.contains(where: {
                        NSIntersectionRange($0, segment.range).length == segment.range.length
                    })
                {
                    return "\(element.kind) hides \(segment.range) outside its markers \(element.markerRanges)"
                }
            } else if let block = blocks[segment.owner] {
                let lines = block.lineRanges
                if let first = lines.first, let last = lines.last,
                    segment.range.location < first.location || NSMaxRange(segment.range) > NSMaxRange(last)
                {
                    return "\(block.kind) segment \(segment.range) is outside its lines"
                }
            }
        }

        for block in styling.visual.blocks where !block.showsSource && block.lineRanges.count >= 2 {
            let leftOut = display.segments.filter {
                $0.owner == block.id && ($0.state == .leftOut || $0.state == .collapsedLine)
            }
            let covered = leftOut.reduce(0) { $0 + $1.range.length }
            if case .table = block.kind {
                let expected = block.lineRanges.dropFirst().reduce(0) { $0 + $1.length }
                if covered != expected {
                    return "table left out \(covered) units, its lines after the first have \(expected)"
                }
            }
            if block.isLastInNote, case .table = block.kind, let last = block.lineRanges.last {
                let units = Array(body.utf16)
                let endsWithBreak = units[NSMaxRange(last) - 1] == 10
                let expected: CharacterState = endsWithBreak ? .collapsedLine : .leftOut
                if display.state(at: last.location) != expected {
                    return "the last line of the note, \(last), is not \(expected)"
                }
            }
        }

        for element in styling.visual.elements.prefix(4) where !element.showsSource {
            for segment in display.segments {
                let baseline = display.runs(in: segment.range)
                let revealed = display.runs(in: segment.range, revealed: [element.id])
                if segment.owner == element.id {
                    if revealed.contains(where: { $0.state != .shown }) {
                        return "revealing \(element.kind) leaves \(segment.range) covered"
                    }
                } else if revealed != baseline {
                    return "revealing \(element.kind) changes \(segment.range) of another owner"
                }
            }
        }
        return nil
    }

    @Test(arguments: Array(0..<300))
    func randomBodiesKeepTheDisplayInvariants(seed: Int) {
        let body = Self.document(seed: UInt64(seed))
        #expect(violation(in: body) == nil, "\(body.debugDescription)")
    }

    @Test func aBodyThatIsNotParsedShowsEverything() {
        let body = String(repeating: "> ", count: 20_001) + "a\n**b**"
        let display = MarkdownStyler().style(body).display
        #expect(display.runs(in: NSRange(location: 0, length: body.utf16.count)).allSatisfy { $0.state == .shown })
        #expect(display.visibleTextStart == 0)
    }
}
