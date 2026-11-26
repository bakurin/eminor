import AppKit
import EMinorCore

@MainActor
final class EditorTheme {
    // Stored with every run so a restyle can tell which runs already carry their style
    static let styleKey = NSAttributedString.Key("app.eminor.styleKinds")

    private static let headingScales: [(SpanKinds, CGFloat)] = [
        (.heading1, 1.6), (.heading2, 1.4), (.heading3, 1.25), (.heading4, 1.15), (.heading5, 1.08), (.heading6, 1.0),
    ]
    private static let blockquoteIndent: CGFloat = 16

    let baseAttributes: [NSAttributedString.Key: Any]
    private let editorFont: EditorFont
    private let pointSize: CGFloat
    private var cache: [SpanKinds: [NSAttributedString.Key: Any]] = [:]

    init(font: EditorFont, size: Int) {
        editorFont = font
        pointSize = CGFloat(size)
        baseAttributes = Self.makeAttributes(
            font: Self.textFont(editorFont: font, size: CGFloat(size)),
            color: .textColor,
            paragraphStyle: NSParagraphStyle.default,
            kinds: []
        )
    }

    func attributes(for kinds: SpanKinds) -> [NSAttributedString.Key: Any] {
        if kinds.isEmpty {
            return baseAttributes
        }
        if let cached = cache[kinds] {
            return cached
        }
        let attributes = makeAttributes(for: kinds)
        cache[kinds] = attributes
        return attributes
    }

    private func makeAttributes(for kinds: SpanKinds) -> [NSAttributedString.Key: Any] {
        var attributes = Self.makeAttributes(
            font: font(for: kinds),
            color: color(for: kinds),
            paragraphStyle: paragraphStyle(for: kinds),
            kinds: kinds
        )
        if kinds.contains(.strikethrough) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if !kinds.isDisjoint(with: [.inlineCode, .codeBlock]) {
            attributes[.backgroundColor] = NSColor.quaternarySystemFill
        }
        return attributes
    }

    private func font(for kinds: SpanKinds) -> NSFont {
        let isCode = kinds.contains(.inlineCode) || kinds.contains(.codeBlock)
        let scale = Self.headingScales.first { kinds.contains($0.0) }?.1 ?? 1.0
        let size = pointSize * scale
        let base: NSFont =
            isCode
            ? .monospacedSystemFont(ofSize: size, weight: .regular)
            : Self.textFont(editorFont: editorFont, size: size)

        var traits: NSFontDescriptor.SymbolicTraits = []
        if Self.headingScales.contains(where: { kinds.contains($0.0) }) || kinds.contains(.strong) {
            traits.insert(.bold)
        }
        if kinds.contains(.emphasis) {
            traits.insert(.italic)
        }
        if traits.isEmpty {
            return base
        }
        let descriptor = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(traits))
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    private func color(for kinds: SpanKinds) -> NSColor {
        if kinds.contains(.syntax) {
            return .tertiaryLabelColor
        }
        if kinds.contains(.link) {
            return .linkColor
        }
        if !kinds.isDisjoint(with: [.blockquote, .listMarker, .taskMarker, .thematicBreak]) {
            return .secondaryLabelColor
        }
        return .textColor
    }

    private func paragraphStyle(for kinds: SpanKinds) -> NSParagraphStyle {
        guard kinds.contains(.blockquote) else {
            return NSParagraphStyle.default
        }
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = Self.blockquoteIndent
        style.headIndent = Self.blockquoteIndent
        return style
    }

    private static func textFont(editorFont: EditorFont, size: CGFloat) -> NSFont {
        switch editorFont {
        case .monospaced: .monospacedSystemFont(ofSize: size, weight: .regular)
        case .proportional: .systemFont(ofSize: size)
        }
    }

    private static func makeAttributes(
        font: NSFont,
        color: NSColor,
        paragraphStyle: NSParagraphStyle,
        kinds: SpanKinds
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
            styleKey: NSNumber(value: kinds.rawValue),
        ]
    }
}
