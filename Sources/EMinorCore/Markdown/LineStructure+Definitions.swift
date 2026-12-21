import Foundation

extension LineStructure {
    struct DefinitionMatch {
        let label: String
        let extraLines: Int
    }

    private static let maxLabelBytes = 999

    /// Matches `[label]: destination "title"` at the start of `first`. `next` gives the following lines without their
    /// container prefix, or `nil` at a blank line or a line outside the container; it is read only while a title may
    /// continue, and the match counts the lines it used.
    static func matchDefinition(
        _ first: ArraySlice<UInt8>,
        next: () -> ArraySlice<UInt8>?
    ) -> DefinitionMatch? {
        let end = first.endIndex
        var index = first.startIndex
        guard index < end, first[index] == UInt8(ascii: "[") else {
            return nil
        }
        let labelStart = index + 1
        index = labelStart
        while index < end, first[index] != UInt8(ascii: "]") {
            if first[index] == UInt8(ascii: "[") {
                return nil
            }
            index += first[index] == UInt8(ascii: "\\") ? 2 : 1
        }
        guard index < end, index - labelStart <= maxLabelBytes, !isBlank(first[labelStart..<index]),
            let label = String(validating: Array(first[labelStart..<index]), as: UTF8.self)
        else {
            return nil
        }
        index += 1
        guard index < end, first[index] == UInt8(ascii: ":") else {
            return nil
        }
        index += 1
        skip(first, &index)
        guard index < end, let afterDestination = destinationEnd(first, from: index) else {
            return nil
        }
        index = afterDestination
        let blanksStart = index
        skip(first, &index)
        if index == end {
            return DefinitionMatch(label: label, extraLines: titleOnNextLine(next))
        }
        guard index > blanksStart, let used = title(in: first, from: index, next: next) else {
            return nil
        }
        return DefinitionMatch(label: label, extraLines: used)
    }

    private static func skip(_ bytes: ArraySlice<UInt8>, _ index: inout Int) {
        while index < bytes.endIndex, bytes[index] == UInt8(ascii: " ") || bytes[index] == UInt8(ascii: "\t") {
            index += 1
        }
    }

    private static func destinationEnd(_ bytes: ArraySlice<UInt8>, from start: Int) -> Int? {
        var index = start
        if bytes[index] == UInt8(ascii: "<") {
            index += 1
            while index < bytes.endIndex, bytes[index] != UInt8(ascii: ">") {
                if bytes[index] == UInt8(ascii: "<") {
                    return nil
                }
                index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
            }
            return index < bytes.endIndex ? index + 1 : nil
        }
        while index < bytes.endIndex, bytes[index] != UInt8(ascii: " "), bytes[index] != UInt8(ascii: "\t") {
            index += 1
        }
        return index > start ? index : nil
    }

    private static func titleOnNextLine(_ next: () -> ArraySlice<UInt8>?) -> Int {
        guard let line = next() else {
            return 0
        }
        var index = line.startIndex
        skip(line, &index)
        guard index < line.endIndex, let used = title(in: line, from: index, next: next) else {
            return 0
        }
        return used + 1
    }

    // Returns the number of following lines the title spans, or nil when it does not close or text follows it
    private static func title(in line: ArraySlice<UInt8>, from start: Int, next: () -> ArraySlice<UInt8>?) -> Int? {
        let opener = line[start]
        let closer: UInt8
        switch opener {
        case UInt8(ascii: "\""), UInt8(ascii: "'"):
            closer = opener
        case UInt8(ascii: "("):
            closer = UInt8(ascii: ")")
        default:
            return nil
        }
        var current = line
        var index = start + 1
        var used = 0
        while true {
            while index < current.endIndex {
                let byte = current[index]
                if byte == UInt8(ascii: "\\") {
                    index += 2
                    continue
                }
                if byte == closer {
                    return isBlank(current[(index + 1)...]) ? used : nil
                }
                if opener == UInt8(ascii: "("), byte == opener {
                    return nil
                }
                index += 1
            }
            guard let following = next() else {
                return nil
            }
            current = following
            index = following.startIndex
            used += 1
        }
    }
}
