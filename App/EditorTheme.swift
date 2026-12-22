import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorTheme {
    // Stored with every run so a restyle can tell which runs already carry their style
    // Shared by the editor and the PDF rendering so the text keeps its metrics
    static let contentInset = NSSize(width: 12, height: 8)
    static let styleKey = NSAttributedString.Key("app.eminor.styleKinds")

    private static let headingScales: [(kinds: SpanKinds, scale: CGFloat)] = [
        (.heading1, 1.6), (.heading2, 1.4), (.heading3, 1.25), (.heading4, 1.15), (.heading5, 1.08), (.heading6, 1.0),
    ]
    private static let codeKinds: SpanKinds = [.inlineCode, .codeBlock]
    private static let blockquoteIndent: CGFloat = 16
    private static let lineSpacingScale: CGFloat = 0.2

    let baseAttributes: [NSAttributedString.Key: Any]
    let pointSize: CGFloat
    // Extra space below each line, shared with the PDF rendering so lines keep their spacing
    let lineSpacing: CGFloat
    private let textBase: Base
    private let codeBase: Base
    private var cache: [SpanKinds: [NSAttributedString.Key: Any]] = [:]

    init(textFont: TextFont, codeFont: CodeFont, size: Int) {
        pointSize = CGFloat(size)
        lineSpacing = CGFloat(size) * Self.lineSpacingScale
        textBase = Self.base(for: textFont)
        codeBase = Self.base(for: codeFont)
        baseAttributes = Self.makeAttributes(
            font: textBase.font(ofSize: CGFloat(size)),
            color: .textColor,
            paragraphStyle: Self.paragraphStyle(lineSpacing: CGFloat(size) * Self.lineSpacingScale),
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
        if !kinds.isDisjoint(with: Self.codeKinds) {
            attributes[.backgroundColor] = NSColor.quaternarySystemFill
        }
        return attributes
    }

    private func font(for kinds: SpanKinds) -> NSFont {
        let isCode = !kinds.isDisjoint(with: Self.codeKinds)
        let heading = Self.headingScales.first { kinds.contains($0.kinds) }
        let scale = heading?.scale ?? 1.0
        let size = pointSize * scale
        let source = isCode ? codeBase : textBase
        let base = source.font(ofSize: size)

        var traits: NSFontDescriptor.SymbolicTraits = []
        if heading != nil || kinds.contains(.strong) {
            traits.insert(.bold)
        }
        if kinds.contains(.emphasis) {
            traits.insert(.italic)
        }
        if traits.isEmpty {
            return base
        }
        if source.usesInstalledFamily {
            return EditorFontFaces.font(base, addingSymbolicTraits: traits)
        }
        let descriptor = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(traits))
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    private func color(for kinds: SpanKinds) -> NSColor {
        if kinds.contains(.syntax) {
            return .tertiaryLabelColor
        }
        if kinds.contains(.codeComment) {
            return .secondaryLabelColor
        }
        if kinds.contains(.codeKeyword) {
            return .systemPink
        }
        if kinds.contains(.codeString) {
            return .systemRed
        }
        if kinds.contains(.codeNumber) {
            return .systemBlue
        }
        if kinds.contains(.link) {
            return .linkColor
        }
        if !kinds.isDisjoint(with: [.listMarker, .taskMarker, .thematicBreak]) {
            return .secondaryLabelColor
        }
        if !kinds.isDisjoint(with: Self.codeKinds) {
            return .systemIndigo
        }
        if kinds.contains(.blockquote) {
            return .secondaryLabelColor
        }
        return .textColor
    }

    private func paragraphStyle(for kinds: SpanKinds) -> NSParagraphStyle {
        let style = Self.paragraphStyle(lineSpacing: lineSpacing)
        guard kinds.contains(.blockquote) else {
            return style
        }
        style.firstLineHeadIndent = Self.blockquoteIndent
        style.headIndent = Self.blockquoteIndent
        return style
    }

    static func paragraphStyle(lineSpacing: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        return style
    }

    private static let monospacedSystemFont: @MainActor (CGFloat) -> NSFont = {
        .monospacedSystemFont(ofSize: $0, weight: .regular)
    }
    private static let proportionalSystemFont: @MainActor (CGFloat) -> NSFont = { .systemFont(ofSize: $0) }

    // A family that is not installed falls back to the system font of its kind
    private static func base(for textFont: TextFont) -> Base {
        switch textFont {
        case .monospaced: Base(family: nil, systemFont: monospacedSystemFont)
        case .proportional: Base(family: nil, systemFont: proportionalSystemFont)
        case .family(let name): Base(family: name, systemFont: proportionalSystemFont)
        }
    }

    private static func base(for codeFont: CodeFont) -> Base {
        switch codeFont {
        case .monospaced: Base(family: nil, systemFont: monospacedSystemFont)
        case .family(let name): Base(family: name, systemFont: monospacedSystemFont)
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

extension EditorTheme {
    fileprivate struct Base {
        let family: String?
        let systemFont: @MainActor (CGFloat) -> NSFont

        @MainActor
        var usesInstalledFamily: Bool {
            family.map { EditorFontFaces.isInstalled($0) } ?? false
        }

        @MainActor
        func font(ofSize size: CGFloat) -> NSFont {
            if let family, let font = EditorFontFaces.font(family: family, size: size) {
                return font
            }
            return systemFont(size)
        }
    }
}
