import Markdown

extension CodeLanguage {
    /// The language named by a fenced code block's info string, if one is known.
    init?(codeBlock: CodeBlock) {
        guard let info = codeBlock.language else {
            return nil
        }
        let word = info.utf8.prefix { !Line.isSpaceOrTab($0) && $0 != UInt8(ascii: "{") }
        guard let language = CodeLanguage.named(ArraySlice(word)) else {
            return nil
        }
        self = language
    }
}
