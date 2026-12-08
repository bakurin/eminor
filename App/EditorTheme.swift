import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorTheme {
    // Stored with every run so a restyle can tell which runs already carry their style
    // Shared by the editor and the preview so the text does not move when the mode changes
    static let contentInset = NSSize(width: 12, height: 8)
    static let styleKey = NSAttributedString.Key("app.eminor.styleKinds")

    private static let headingScales: [(kinds: SpanKinds, scale: CGFloat)] = [
        (.heading1, 1.6), (.heading2, 1.4), (.heading3, 1.25), (.heading4, 1.15), (.heading5, 1.08), (.heading6, 1.0),
    ]
    private static let codeKinds: SpanKinds = [.inlineCode, .codeBlock]
    private static let blockquoteIndent: CGFloat = 16
    private static let lineSpacingScale: CGFloat = 0.2

    let baseAttributes: [NSAttributedString.Key: Any]
    private let editorFont: EditorFont
    let pointSize: CGFloat
    // Extra space below each line, shared with the preview so lines do not move when the mode changes
    let lineSpacing: CGFloat
    private let usesInstalledFamily: Bool
    private var cache: [SpanKinds: [NSAttributedString.Key: Any]] = [:]

    init(font: EditorFont, size: Int) {
        editorFont = font
        pointSize = CGFloat(size)
        lineSpacing = CGFloat(size) * Self.lineSpacingScale
        if case .family(let name) = font {
            usesInstalledFamily = EditorFontFaces.isInstalled(name)
        } else {
            usesInstalledFamily = false
        }
        baseAttributes = Self.makeAttributes(
            font: Self.textFont(editorFont: font, size: CGFloat(size)),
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
        // Code stays monospaced under the proportional font; otherwise it follows the text font
        let base: NSFont =
            isCode && editorFont == .proportional
            ? .monospacedSystemFont(ofSize: size, weight: .regular)
            : Self.textFont(editorFont: editorFont, size: size)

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
        if usesInstalledFamily {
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

    private static func textFont(editorFont: EditorFont, size: CGFloat) -> NSFont {
        switch editorFont {
        case .monospaced: .monospacedSystemFont(ofSize: size, weight: .regular)
        case .proportional: .systemFont(ofSize: size)
        case .family(let name):
            EditorFontFaces.font(family: name, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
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
