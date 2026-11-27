import Foundation

/// Reads and changes the config file at `<home>/.config/eminor/config.json`.
///
/// Every change is a read-modify-write of one key or a few keys; the rest of the file, including unknown keys
/// and invalid values, is written back as it was read. An invalid file or one with a newer format version is
/// never written. Changes from separate processes are not locked against each other: when two land at the same
/// instant, one of them can be lost.
public struct ConfigStore: Sendable {
    /// The config file. It may not exist yet.
    public let fileURL: URL

    private let configDirectoryURL: URL
    private let dotConfigDirectoryURL: URL

    /// A store for the config file under `homeDirectory`. Nothing is read or created until it is used.
    public init(homeDirectory: URL) {
        dotConfigDirectoryURL = homeDirectory.appending(path: ".config", directoryHint: .isDirectory)
        configDirectoryURL = dotConfigDirectoryURL.appending(path: "eminor", directoryHint: .isDirectory)
        fileURL = configDirectoryURL.appending(path: "config.json", directoryHint: .notDirectory)
    }

    /// Reads and parses the config file.
    ///
    /// - Returns: The document, or `nil` when there is no file, including when the file is a symbolic link whose
    ///   target does not exist.
    /// - Throws: ``ConfigError/readFailed(_:)`` when the file exists but cannot be read; the errors of
    ///   ``ConfigFile/init(parsing:)`` when it is not a valid document.
    public func load() throws(ConfigError) -> ConfigFile? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            if Self.isMissingFile(error) {
                return nil
            }
            throw .readFailed(fileURL)
        }
        return try ConfigFile(parsing: data)
    }

    /// Applies `change` to the current document and writes the result.
    ///
    /// `change` is expected to edit the document with ``ConfigFile/set(_:to:)`` and ``ConfigFile/unset(_:)``;
    /// replacing it as a whole discards the unknown keys and invalid values the file holds.
    ///
    /// A missing file starts as an empty document. When the change leaves the serialised document byte for byte
    /// as it was, nothing is written or created, so a hand-formatted file keeps its layout. Otherwise the config
    /// directories are created if missing (`eminor` with mode `0700`; existing directories keep their modes) and
    /// the file is replaced atomically. A symbolic link at the file path is written through to its target and
    /// stays a link.
    ///
    /// - Returns: The document after the change.
    /// - Throws: ``ConfigError/invalidJSON`` or ``ConfigError/notAnObject`` when the file is not a valid
    ///   document, ``ConfigError/newerVersion`` when it has a newer format version, and
    ///   ``ConfigError/readFailed(_:)`` when it cannot be read; `change` is then not called. Any error thrown by
    ///   `change`, such as ``SettingValueError``, unchanged; ``ConfigError/newerVersion`` when the changed document
    ///   has a newer format version; nothing is written then. ``ConfigError/writeFailed(_:)`` when the directories
    ///   or the file cannot be written, including when the file is a symbolic link whose target does not exist.
    @discardableResult
    public func update(_ change: (inout ConfigFile) throws -> Void) throws -> ConfigFile {
        let original = try load() ?? ConfigFile()
        if original.isReadOnly {
            throw ConfigError.newerVersion
        }
        var edited = original
        try change(&edited)
        if edited.isReadOnly {
            throw ConfigError.newerVersion
        }
        let data = edited.serialized()
        // Compared as bytes: equality of the documents would treat NFC and NFD spellings of a value as the same
        if data == original.serialized() {
            return edited
        }
        try write(data)
        return edited
    }

    /// Creates the config file with only the format version when nothing exists at ``fileURL``.
    ///
    /// The directories are created as ``update(_:)`` does and the file is written atomically with the bytes an
    /// empty document serialises to. An existing file, valid or not, a directory at the path and a link to an
    /// existing target are left alone.
    ///
    /// - Returns: Whether the file was created.
    /// - Throws: ``ConfigError/writeFailed(_:)`` when the directories or the file cannot be written, including
    ///   when the file is a symbolic link whose target does not exist.
    @discardableResult
    public func createIfMissing() throws(ConfigError) -> Bool {
        let manager = FileManager.default
        let path = fileURL.path(percentEncoded: false)
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try manager.attributesOfItem(atPath: path)
        } catch {
            guard Self.isMissingFile(error) else {
                throw .writeFailed(fileURL)
            }
            try createDirectories()
            try write(ConfigFile().serialized())
            return true
        }
        // A link whose target is missing would be replaced by a regular file
        if attributes[.type] as? FileAttributeType == .typeSymbolicLink, !manager.fileExists(atPath: path) {
            throw .writeFailed(fileURL)
        }
        return false
    }

    private func write(_ data: Data) throws(ConfigError) {
        let target = try writeTarget()
        do {
            try data.write(to: target, options: .atomic)
        } catch {
            throw .writeFailed(target)
        }
    }

    private func writeTarget() throws(ConfigError) -> URL {
        let manager = FileManager.default
        let path = fileURL.path(percentEncoded: false)
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try manager.attributesOfItem(atPath: path)
        } catch {
            guard Self.isMissingFile(error) else {
                throw .writeFailed(fileURL)
            }
            try createDirectories()
            return fileURL
        }
        guard attributes[.type] as? FileAttributeType == .typeSymbolicLink else {
            return fileURL
        }
        // A link whose target is missing would be replaced by a regular file
        guard manager.fileExists(atPath: path) else {
            throw .writeFailed(fileURL)
        }
        return fileURL.resolvingSymlinksInPath()
    }

    private func createDirectories() throws(ConfigError) {
        try Self.createDirectory(dotConfigDirectoryURL, attributes: [:])
        try Self.createDirectory(configDirectoryURL, attributes: [.posixPermissions: 0o700])
    }

    // Creating both levels at once would give `~/.config` the private mode as well
    private static func createDirectory(_ url: URL, attributes: [FileAttributeKey: Any]) throws(ConfigError) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: attributes)
        } catch {
            // An existing directory, possibly created by another process in the meantime, is what was wanted
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(
                atPath: url.path(percentEncoded: false),
                isDirectory: &isDirectory
            )
            guard exists, isDirectory.boolValue else {
                throw .writeFailed(url)
            }
        }
    }

    private static func isMissingFile(_ error: any Error) -> Bool {
        if let cocoaError = error as? CocoaError {
            return cocoaError.code == .fileReadNoSuchFile || cocoaError.code == .fileNoSuchFile
        }
        if let posixError = error as? POSIXError {
            return posixError.code == .ENOENT
        }
        return false
    }
}
