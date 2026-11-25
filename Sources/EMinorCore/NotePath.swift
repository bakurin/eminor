/// A note's path relative to the notes root, such as `work/clients/acme.md`.
///
/// Components are separated by `/`. No component is empty or starts with `.`, so `.`, `..` and dot directories
/// such as `.trash` cannot be reached; no component contains NUL; the filename ends in `.md`, compared
/// case-insensitively.
///
/// Equality, hashing and ordering use the UTF-8 bytes of ``description``: the NFC and NFD spellings of `café.md`
/// and case variants such as `Acme.md` and `acme.md` are different paths.
public struct NotePath: Hashable, Sendable, Comparable, CustomStringConvertible {
    /// The parent folder relative to the root: `""` for the root, `work/clients` when nested.
    public let folder: String
    /// The filename, including its extension.
    public let filename: String
    /// The folder and filename joined with `/`.
    public let description: String

    var folderComponents: [String] {
        Self.splitFolder(folder)
    }

    /// The filename without its `.md` extension, in any case: `acme` for `acme.md` and for `acme.MD`.
    public var filenameStem: String {
        String(Substring(filename.utf8.dropLast(Self.extensionBytes.count)))
    }

    // The extension as spelled in the filename, such as `.md` or `.MD`
    var filenameExtension: String {
        String(Substring(filename.utf8.suffix(Self.extensionBytes.count)))
    }

    /// Validates a root-relative path such as `work/clients/acme.md`.
    ///
    /// - Throws: `StoreError.invalidPath` with `relativePath` when the path breaks a rule.
    public init(_ relativePath: String) throws(StoreError) {
        let components = Self.components(of: relativePath)
        guard let filename = components.last, Self.isValidFilename(filename),
            components.dropLast().allSatisfy(Self.isValidComponent)
        else {
            throw .invalidPath(relativePath)
        }
        self.folder = components.dropLast().joined(separator: "/")
        self.filename = filename
        self.description = relativePath
    }

    /// Validates a folder (`""` for the root) and a filename and joins them.
    ///
    /// - Throws: `StoreError.invalidPath` with the joined path when the folder or the filename breaks a rule, or
    ///   when `filename` contains `/`.
    public init(folder: String, filename: String) throws(StoreError) {
        let joined = folder.isEmpty ? filename : "\(folder)/\(filename)"
        guard Self.components(of: filename).count == 1, Self.isValidFilename(filename),
            Self.splitFolder(folder).allSatisfy(Self.isValidComponent)
        else {
            throw .invalidPath(joined)
        }
        self.folder = folder
        self.filename = filename
        self.description = joined
    }

    /// Validates a note ref given as a path, such as `work/acme`, appending `.md` unless `ref` already ends in
    /// `.md`, compared case-insensitively.
    ///
    /// - Throws: `StoreError.invalidPath` with `ref` as given when the resulting path breaks a rule.
    public init(withOptionalExtension ref: String) throws(StoreError) {
        let relativePath = Self.hasNoteExtension(ref) ? ref : ref + Self.defaultExtension
        do throws(StoreError) {
            try self.init(relativePath)
        } catch {
            throw .invalidPath(ref)
        }
    }

    // Splits a folder (`""` for the root) into components after checking them with the rules for a path's folder
    static func validatedFolderComponents(_ folder: String) throws(StoreError) -> [String] {
        let parts = splitFolder(folder)
        guard parts.allSatisfy(isValidComponent) else {
            throw .invalidPath(folder)
        }
        return parts
    }

    // The filename a new note with `stem` gets
    static func filename(stem: String) -> String {
        stem + defaultExtension
    }

    public static func == (lhs: NotePath, rhs: NotePath) -> Bool {
        lhs.description.utf8.elementsEqual(rhs.description.utf8)
    }

    public static func < (lhs: NotePath, rhs: NotePath) -> Bool {
        lhs.description.utf8.lexicographicallyPrecedes(rhs.description.utf8)
    }

    public func hash(into hasher: inout Hasher) {
        for byte in description.utf8 {
            hasher.combine(byte)
        }
    }

    private static let separator = UInt8(ascii: "/")
    private static let dot = UInt8(ascii: ".")
    private static let defaultExtension = ".md"
    private static let extensionBytes = Array(defaultExtension.utf8)

    // Splitting and prefix checks work on bytes because `/` or `.` followed by a combining mark forms a single
    // `Character`, which character-based APIs would not split on or recognise as a prefix
    private static func components(of path: String) -> [String] {
        path.utf8.split(separator: separator, omittingEmptySubsequences: false).map { String(Substring($0)) }
    }

    private static func splitFolder(_ folder: String) -> [String] {
        folder.isEmpty ? [] : components(of: folder)
    }

    private static func isValidComponent(_ component: String) -> Bool {
        guard let first = component.utf8.first else {
            return false
        }
        return first != dot && !component.utf8.contains(0)
    }

    private static func isValidFilename(_ filename: String) -> Bool {
        isValidComponent(filename) && hasNoteExtension(filename)
    }

    private static func hasNoteExtension(_ name: String) -> Bool {
        let suffix = name.utf8.suffix(extensionBytes.count)
        return suffix.count == extensionBytes.count
            && zip(suffix, extensionBytes).allSatisfy { byte, expected in
                asciiLowercased(byte) == expected
            }
    }

    private static func asciiLowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 32 : byte
    }
}
