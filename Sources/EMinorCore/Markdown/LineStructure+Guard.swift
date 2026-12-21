import Foundation

extension LineStructure {
    /// Whether a line can be the subject of a Return or Tab rule, so the caller reads the context only for lines
    /// that pass: one that starts an item or a quote, a table row, or a continuation line.
    static func mayStartScanForReturnOrTab(_ line: some Collection<UInt8>) -> Bool {
        var first: UInt8?
        var startsWithBlank = false
        var isFirst = true
        var hasPipe = false
        for byte in line {
            if isFirst {
                startsWithBlank = byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t")
                isFirst = false
            }
            if first == nil, byte != UInt8(ascii: " "), byte != UInt8(ascii: "\t") {
                first = byte
            }
            if byte == UInt8(ascii: "|") {
                hasPipe = true
            }
        }
        if startsWithBlank || hasPipe {
            return true
        }
        guard let first else {
            return false
        }
        switch first {
        case UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: ">"):
            return true
        default:
            return CharacterClass.isASCIIDigit(first)
        }
    }

    /// Whether the line below the caret's line can close a fenced block, which is what `↓` on a code line looks for.
    static func mayStartScanForDown(nextLine line: some Collection<UInt8>) -> Bool {
        var index = line.startIndex
        while index < line.endIndex {
            let byte = line[index]
            if byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: ">") {
                index = line.index(after: index)
                continue
            }
            guard byte == UInt8(ascii: "`") || byte == UInt8(ascii: "~") else {
                return false
            }
            var run = 0
            while index < line.endIndex, line[index] == byte {
                run += 1
                index = line.index(after: index)
            }
            return run >= 3
        }
        return false
    }
}
