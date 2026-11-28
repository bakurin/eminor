import Foundation

// Every delimiter is ASCII and continuation bytes never match ASCII, so token ranges fall on character boundaries
struct CodeHighlighter: Sendable {
    struct Token: Sendable, Equatable {
        let range: Range<Int>
        let kind: SpanKinds
    }

    let language: CodeLanguage

    // Block comments and multi-line strings carry over to the following lines and end with the block. Every token lies
    // inside one line range, so a construct that spans lines yields one token per non-empty line
    func tokens(in bytes: [UInt8], lines: [Range<Int>]) -> [Token] {
        var tokens: [Token] = []
        var lowered: [UInt8] = []
        var state = State.code
        for line in lines {
            scan(bytes, line, state: &state, into: &tokens, lowered: &lowered)
        }
        return tokens
    }

    private enum State {
        case code
        case blockComment(CodeLanguage.BlockComment)
        case string(CodeLanguage.StringRule)
    }

    private func scan(
        _ bytes: [UInt8],
        _ line: Range<Int>,
        state: inout State,
        into tokens: inout [Token],
        lowered: inout [UInt8]
    ) {
        var index = resume(
            bytes,
            from: line.lowerBound,
            tokenStart: line.lowerBound,
            in: line,
            state: &state,
            into: &tokens
        )
        while index < line.upperBound {
            let byte = bytes[index]
            if isLineCommentStart(bytes, at: index, in: line) {
                tokens.append(Token(range: index..<line.upperBound, kind: .codeComment))
                return
            }
            if let comment = language.blockComment, Self.matches(bytes, comment.open, at: index, in: line) {
                state = .blockComment(comment)
                index = resume(
                    bytes,
                    from: index + comment.open.count,
                    tokenStart: index,
                    in: line,
                    state: &state,
                    into: &tokens
                )
                continue
            }
            if let rule = stringRule(bytes, at: index, in: line) {
                state = .string(rule)
                index = resume(
                    bytes,
                    from: index + rule.delimiter.count,
                    tokenStart: index,
                    in: line,
                    state: &state,
                    into: &tokens
                )
                continue
            }
            guard Self.isWordByte(byte) else {
                index += 1
                continue
            }
            let start = index
            if CharacterClass.isASCIIDigit(byte) {
                index = numberEnd(bytes, from: index, in: line)
                tokens.append(Token(range: start..<index, kind: .codeNumber))
                continue
            }
            while index < line.upperBound, Self.isWordByte(bytes[index]) {
                index += 1
            }
            if isKeyword(bytes, start..<index, lowered: &lowered) {
                tokens.append(Token(range: start..<index, kind: .codeKeyword))
            }
        }
    }

    // Shell and YAML need a boundary so that `$#` and `a#b` stay code; elsewhere `#` starts a comment anywhere
    private func isLineCommentStart(_ bytes: [UInt8], at index: Int, in line: Range<Int>) -> Bool {
        language.lineComments.contains { marker in
            guard Self.matches(bytes, marker, at: index, in: line) else {
                return false
            }
            guard language.needsSpaceBeforeHash, marker == [UInt8(ascii: "#")], index > line.lowerBound else {
                return true
            }
            return bytes[index - 1] == UInt8(ascii: " ") || bytes[index - 1] == UInt8(ascii: "\t")
        }
    }

    private func stringRule(_ bytes: [UInt8], at index: Int, in line: Range<Int>) -> CodeLanguage.StringRule? {
        language.stringRules.first { rule in
            guard Self.matches(bytes, rule.delimiter, at: index, in: line) else {
                return false
            }
            return !rule.needsNonWordBefore || index == line.lowerBound || !Self.isWordByte(bytes[index - 1])
        }
    }

    private func resume(
        _ bytes: [UInt8],
        from index: Int,
        tokenStart start: Int,
        in line: Range<Int>,
        state: inout State,
        into tokens: inout [Token]
    ) -> Int {
        switch state {
        case .code:
            return index
        case .blockComment(let comment):
            return continueBlockComment(
                bytes,
                comment,
                from: index,
                tokenStart: start,
                in: line,
                state: &state,
                into: &tokens
            )
        case .string(let rule):
            return continueString(bytes, rule, from: index, tokenStart: start, in: line, state: &state, into: &tokens)
        }
    }

    private func continueBlockComment(
        _ bytes: [UInt8],
        _ comment: CodeLanguage.BlockComment,
        from index: Int,
        tokenStart start: Int,
        in line: Range<Int>,
        state: inout State,
        into tokens: inout [Token]
    ) -> Int {
        var end = index
        var isClosed = false
        while end < line.upperBound {
            if Self.matches(bytes, comment.close, at: end, in: line) {
                end += comment.close.count
                isClosed = true
                break
            }
            end += 1
        }
        if end > start {
            tokens.append(Token(range: start..<end, kind: .codeComment))
        }
        if isClosed {
            state = .code
        }
        return end
    }

    private func continueString(
        _ bytes: [UInt8],
        _ rule: CodeLanguage.StringRule,
        from index: Int,
        tokenStart start: Int,
        in line: Range<Int>,
        state: inout State,
        into tokens: inout [Token]
    ) -> Int {
        var end = index
        var isClosed = false
        while end < line.upperBound {
            if rule.escape == .backslash, bytes[end] == UInt8(ascii: "\\") {
                end = min(end + 2, line.upperBound)
            } else if Self.matches(bytes, rule.delimiter, at: end, in: line) {
                if rule.escape == .doubledDelimiter, Self.matches(bytes, rule.delimiter, at: end + 1, in: line) {
                    end += 2
                } else {
                    end += rule.delimiter.count
                    isClosed = true
                    break
                }
            } else {
                end += 1
            }
        }
        if end > start {
            tokens.append(Token(range: start..<end, kind: .codeString))
        }
        state = isClosed || !rule.spansLines ? .code : .string(rule)
        return end
    }

    private static func matches(_ bytes: [UInt8], _ pattern: [UInt8], at index: Int, in line: Range<Int>) -> Bool {
        guard index + pattern.count <= line.upperBound else {
            return false
        }
        for offset in 0..<pattern.count where bytes[index + offset] != pattern[offset] {
            return false
        }
        return true
    }

    // A dot continues the number only when a digit follows, so `1..5` and `0.5.toFixed` end where expected
    private func numberEnd(_ bytes: [UInt8], from start: Int, in line: Range<Int>) -> Int {
        var index = start
        while index < line.upperBound {
            if Self.isWordByte(bytes[index]) {
                index += 1
            } else if bytes[index] == UInt8(ascii: "."), index + 1 < line.upperBound,
                CharacterClass.isASCIIDigit(bytes[index + 1])
            {
                index += 2
            } else {
                break
            }
        }
        return index
    }

    private func isKeyword(_ bytes: [UInt8], _ range: Range<Int>, lowered: inout [UInt8]) -> Bool {
        guard range.count <= language.longestKeywordLength else {
            return false
        }
        guard language.isCaseInsensitive else {
            return language.keywords.contains(bytes[range])
        }
        lowered.removeAll(keepingCapacity: true)
        for byte in bytes[range] {
            lowered.append(CharacterClass.asciiLowercased(byte))
        }
        return language.keywords.contains(lowered[...])
    }

    private static func isWordByte(_ byte: UInt8) -> Bool {
        CharacterClass.isASCIIDigit(byte) || CharacterClass.isASCIILetter(byte) || byte == UInt8(ascii: "_")
            || byte == UInt8(ascii: "$") || byte >= 0x80
    }
}
