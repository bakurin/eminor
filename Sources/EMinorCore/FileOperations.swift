import Foundation

// File primitives for one notes root. Paths given to it are already canonical; deciding which file to touch is the
// caller's job. A file "exists" only when its folder lists a byte-identical entry, because `fileExists` ignores case
// and normalisation on APFS
struct FileOperations: Sendable {
    private static let maximumCandidateCount = 1000
    private static let temporaryNamePrefix = ".eminor-"
    private static let temporaryNameSuffix = ".tmp"

    let root: URL
    private let fileAccess: any FileAccessCoordinating
    private let replacementDirectory: @Sendable (URL) throws -> URL
    private let renameItem: @Sendable (URL, URL) throws -> Void

    // `renameItem` must refuse an existing destination; tests replace it to reach failures no volume reports on demand
    init(
        root: URL,
        fileAccess: any FileAccessCoordinating,
        replacementDirectory: @escaping @Sendable (URL) throws -> URL = FileOperations.systemReplacementDirectory,
        renameItem: @escaping @Sendable (URL, URL) throws -> Void = FileOperations.systemRenameItem
    ) {
        self.root = root
        self.fileAccess = fileAccess
        self.replacementDirectory = replacementDirectory
        self.renameItem = renameItem
    }

    static func systemReplacementDirectory(for target: URL) throws -> URL {
        try FileManager.default.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: target,
            create: true
        )
    }

    static func systemRenameItem(at source: URL, to destination: URL) throws {
        try FileManager.default.moveItem(at: source, to: destination)
    }

    // Dot-prefixed and not `.md`, so no scanner ever takes a leftover for a note
    static func makeTemporaryName() -> String {
        temporaryNamePrefix + UUID().uuidString + temporaryNameSuffix
    }

    // Byte-exact, since only names this store made count
    static func isTemporaryName(_ name: String) -> Bool {
        let bytes = name.utf8
        let prefix = temporaryNamePrefix.utf8
        let suffix = temporaryNameSuffix.utf8
        return bytes.count >= prefix.count + suffix.count && bytes.starts(with: prefix)
            && bytes.suffix(suffix.count).elementsEqual(suffix)
    }

    func folderURL(_ components: [String]) -> URL {
        components.reduce(root) { folder, component in
            folder.appending(component: component, directoryHint: .notDirectory)
        }
    }

    func url(for path: NotePath) -> URL {
        folderURL(path.folderComponents).appending(component: path.filename, directoryHint: .notDirectory)
    }

    // MARK: Listing

    // A missing folder, such as one removed during a scan, has no entries
    static func entryNames(in folder: URL) throws(StoreError) -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch  where Self.isMissingFile(error) {
            return []
        } catch {
            throw .io(folder, reason: "list folder")
        }
    }

    // Resolves root-relative components to the spelling on disk: a byte-identical entry wins, otherwise the only
    // entry with the same collision key. Components without a match, and everything below them, are kept as given
    func canonicalComponents(_ components: [String]) throws(StoreError) -> [String] {
        var result: [String] = []
        var folder = root
        var isMissing = false
        for component in components {
            let spelling = isMissing ? nil : Self.match(component, in: try Self.entryNames(in: folder))
            isMissing = spelling == nil
            let resolved = spelling ?? component
            result.append(resolved)
            folder = folder.appending(component: resolved, directoryHint: .notDirectory)
        }
        return result
    }

    // Expects components already checked for symbolic links, since creating missing parents follows them
    func createFolder(_ components: [String]) throws(StoreError) {
        let folder = folderURL(components)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw .io(folder, reason: "create folder")
        }
    }

    // MARK: Reading

    // The size is checked before the bytes are read, so a huge file never lands in memory
    func read(_ path: NotePath, maximumSize: Int? = nil) throws(StoreError) -> Data? {
        try fileAccess.coordinateReading(at: url(for: path)) { (coordinatedURL) throws(StoreError) -> Data? in
            if let maximumSize, try Self.size(of: coordinatedURL) > maximumSize {
                throw .tooLarge(path)
            }
            return try contents(of: coordinatedURL)
        }
    }

    // Coordinated as a write, so other apps save their pending edits before the bytes are read
    func readFlushingWriters(_ path: NotePath) throws(StoreError) -> Data? {
        try fileAccess.coordinateWriting(at: url(for: path)) { (coordinatedURL) throws(StoreError) -> Data? in
            try contents(of: coordinatedURL)
        }
    }

    // Returns nil when nothing exists at `path`. A symbolic link is not followed
    func attributes(of path: NotePath) throws(StoreError) -> FileAttributes? {
        try FileAttributes.read(at: url(for: path))
    }

    // MARK: Writing

    // Replaces the note at `path` in one coordinated write, and only while it still holds `expected`
    func replace(_ path: NotePath, ifContentsEqual expected: Data, with data: Data) throws(StoreError) {
        try fileAccess.coordinateWriting(at: url(for: path)) { (coordinatedURL) throws(StoreError) in
            guard let current = try contents(of: coordinatedURL) else {
                throw .notFound(path)
            }
            guard current == expected else {
                throw .conflict(path)
            }
            try replace(coordinatedURL, with: data)
        }
    }

    // Removes the note at `path` in one coordinated write, and only while its bytes satisfy `isRemovable`. Returns
    // whether it removed the file; a missing file is left as it is
    func remove(_ path: NotePath, ifContents isRemovable: (Data) -> Bool) throws(StoreError) -> Bool {
        try fileAccess.coordinateWriting(at: url(for: path)) { (coordinatedURL) throws(StoreError) -> Bool in
            guard let current = try contents(of: coordinatedURL), isRemovable(current) else {
                return false
            }
            do {
                try FileManager.default.removeItem(at: coordinatedURL)
            } catch  where Self.isMissingFile(error) {
                return false
            } catch {
                throw .io(coordinatedURL, reason: "remove file")
            }
            return true
        }
    }

    // Claims the first candidate name whose collision key is free in `folder` and writes `data` to it. Each attempt
    // creates an empty placeholder exclusively and fills it only while it is still empty, so a concurrent writer
    // never loses its file and two writers never share a name. Returns the claimed name as spelled on disk, which
    // can differ from the candidate's normalisation. `afterCreatingPlaceholder` lets tests act as another writer
    // between creating and filling the placeholder
    func claim(
        _ candidates: some Sequence<String>,
        in folder: URL,
        data: Data,
        afterCreatingPlaceholder: (URL) -> Void = { _ in }
    ) throws(StoreError) -> String {
        try firstFreeName(candidates, in: folder) { (candidate) throws(StoreError) -> Bool in
            try fileAccess.coordinateWriting(at: candidate) { (placeholder) throws(StoreError) -> Bool in
                guard try createPlaceholder(at: placeholder) else {
                    return false
                }
                afterCreatingPlaceholder(placeholder)
                do throws(StoreError) {
                    guard try contents(of: placeholder)?.isEmpty == true else {
                        return false
                    }
                    try replace(placeholder, with: data)
                } catch {
                    removeIfEmpty(placeholder)
                    throw error
                }
                return true
            }
        }
    }

    // MARK: Moving

    // Moves a note without ever replacing another file. A target that differs from the source only in case or
    // normalisation renames the same file; any other clashing entry in the target folder is `nameTaken`. Returns the
    // target filename as spelled on disk, which can differ from the requested normalisation
    func move(_ source: NotePath, to target: NotePath) throws(StoreError) -> String {
        let sourceFolder = folderURL(source.folderComponents)
        // Only a byte-identical entry is the source: a volume that ignores case would move another spelling too
        guard try Self.entryNames(in: sourceFolder).contains(where: { Self.hasSameBytes($0, source.filename) }) else {
            throw .notFound(source)
        }
        guard source != target else {
            return source.filename
        }
        let isSameFolder = Self.hasSameBytes(source.folder, target.folder)
        let targetKey = Slug.collisionKey(target.filename)
        let hasClash = try Self.entryNames(in: folderURL(target.folderComponents)).contains { name in
            Self.hasSameBytes(Slug.collisionKey(name), targetKey)
                && !(isSameFolder && Self.hasSameBytes(name, source.filename))
        }
        guard !hasClash else {
            throw .nameTaken(target)
        }
        let isRespelling = isSameFolder && Self.hasSameBytes(Slug.collisionKey(source.filename), targetKey)
        _ = try fileAccess.coordinateMoving(from: url(for: source), to: url(for: target)) {
            (from, to) throws(StoreError) -> Bool in
            if try rename(from, to: to, source: source) {
                return true
            }
            guard isRespelling else {
                throw .nameTaken(target)
            }
            try respell(from, to: to, target: target)
            return true
        }
        return try diskSpelling(of: target.filename, in: folderURL(target.folderComponents))
    }

    // Moves a note into `folder` under the first candidate name whose collision key is free there, never replacing
    // another file: a name taken by the time of the move makes it try the next candidate. Returns the name as
    // spelled on disk
    func moveUnderFreeName(
        _ source: NotePath,
        into folder: URL,
        candidates: some Sequence<String>
    ) throws(StoreError) -> String {
        try firstFreeName(candidates, in: folder) { (destination) throws(StoreError) -> Bool in
            try fileAccess.coordinateMoving(from: url(for: source), to: destination) {
                (from, to) throws(StoreError) -> Bool in
                try rename(from, to: to, source: source)
            }
        }
    }

    // MARK: Symbolic links

    // Our tools never follow a symbolic link inside the root, so a link cannot lead a write outside it
    func checkFolder(_ components: [String]) throws(StoreError) {
        var folder = root
        for component in components {
            folder = folder.appending(component: component, directoryHint: .notDirectory)
            switch try Self.entryType(folder) {
            case nil:
                return
            case .typeSymbolicLink?:
                throw .invalidPath(components.joined(separator: "/"))
            default:
                continue
            }
        }
    }

    // MARK: Entry types

    // A missing root, such as an unmounted volume, must not pass for an empty notes folder
    static func checkRoot(_ root: URL) throws(StoreError) {
        guard try entryType(root) == .typeDirectory else {
            throw .io(root, reason: "open notes folder")
        }
    }

    func checkRoot() throws(StoreError) {
        try Self.checkRoot(root)
    }

    // Does not follow a symbolic link. Returns nil when nothing exists at `path`
    func entryType(of path: NotePath) throws(StoreError) -> FileAttributeType? {
        try Self.entryType(url(for: path))
    }

    // Does not follow a symbolic link
    func isDirectory(_ components: [String]) throws(StoreError) -> Bool {
        try Self.entryType(folderURL(components)) == .typeDirectory
    }

    // Does not follow a symbolic link. Returns nil when nothing exists at `url`
    static func entryType(_ url: URL) throws(StoreError) -> FileAttributeType? {
        do {
            let itemAttributes = try FileManager.default.attributesOfItem(atPath: url.path)
            return itemAttributes[.type] as? FileAttributeType
        } catch  where Self.isMissingFile(error) {
            return nil
        } catch {
            throw .io(url, reason: "read file attributes")
        }
    }

    // A missing file has no size to exceed a limit; reading it reports it as missing
    private static func size(of url: URL) throws(StoreError) -> Int {
        do {
            let itemAttributes = try FileManager.default.attributesOfItem(atPath: url.path)
            return (itemAttributes[.size] as? NSNumber)?.intValue ?? 0
        } catch  where Self.isMissingFile(error) {
            return 0
        } catch {
            throw .io(url, reason: "read file attributes")
        }
    }

    // A path that runs through a regular file names nothing, just like a path through a missing folder
    static func isMissingFile(_ error: any Error) -> Bool {
        let missingCodes: Set<POSIXErrorCode> = [.ENOENT, .ENOTDIR]
        if let error = error as? CocoaError {
            if error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                return true
            }
            // Some failures arrive as a generic Cocoa error wrapping the POSIX one
            guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
                underlying.domain == NSPOSIXErrorDomain,
                let code = POSIXErrorCode(rawValue: Int32(underlying.code))
            else {
                return false
            }
            return missingCodes.contains(code)
        }
        return (error as? POSIXError).map { missingCodes.contains($0.code) } ?? false
    }

    // MARK: Private helpers

    // Uncoordinated: for use inside a block the caller already coordinates
    private func contents(of url: URL) throws(StoreError) -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch  where Self.isMissingFile(error) {
            return nil
        } catch {
            throw .io(url, reason: "read file")
        }
    }

    // Uncoordinated: for use inside a block the caller already coordinates
    private func replace(_ target: URL, with data: Data) throws(StoreError) {
        let targetFolder = target.deletingLastPathComponent()
        let directory: URL
        do {
            directory = try replacementDirectory(target)
        } catch {
            throw .io(target, reason: "create replacement directory")
        }
        defer {
            removeReplacementDirectory(directory, targetFolder: targetFolder)
        }
        // A replacement directory inside the root would show up as a folder of notes, so the temporary file goes
        // next to the target instead, where its hidden name keeps it out of every listing
        let temporaryFolder = isInsideRoot(directory) ? targetFolder : directory
        let temporary = temporaryFolder.appending(component: Self.makeTemporaryName(), directoryHint: .notDirectory)
        defer {
            // The file is gone after a successful replace; a leftover is hidden and never read as a note
            try? FileManager.default.removeItem(at: temporary)
        }
        do {
            try data.write(to: temporary, options: .withoutOverwriting)
        } catch {
            throw .io(target, reason: "write temporary file")
        }
        do {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: temporary)
        } catch {
            throw .io(target, reason: "replace file")
        }
    }

    private func collisionKeys(in folder: URL) throws(StoreError) -> Set<String> {
        Set(try Self.entryNames(in: folder).map(Slug.collisionKey))
    }

    // Tries the candidates whose collision key is free in `folder`, at most `maximumCandidateCount` of them, until
    // `attempt` succeeds with one. Returns that name as spelled on disk
    private func firstFreeName(
        _ candidates: some Sequence<String>,
        in folder: URL,
        attempt: (URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> String {
        let takenKeys = try collisionKeys(in: folder)
        for name in candidates.prefix(Self.maximumCandidateCount) where !takenKeys.contains(Slug.collisionKey(name)) {
            if try attempt(folder.appending(component: name, directoryHint: .notDirectory)) {
                return try diskSpelling(of: name, in: folder)
            }
        }
        throw .io(folder, reason: "find a free filename")
    }

    private static func match(_ component: String, in names: [String]) -> String? {
        if names.contains(where: { hasSameBytes($0, component) }) {
            return component
        }
        let key = Slug.collisionKey(component)
        let variants = names.filter { hasSameBytes(Slug.collisionKey($0), key) }
        return variants.count == 1 ? variants[0] : nil
    }

    // Some platforms store a name in another normalisation than the one it was created with
    private func diskSpelling(of name: String, in folder: URL) throws(StoreError) -> String {
        Self.match(name, in: try Self.entryNames(in: folder)) ?? name
    }

    private static func hasSameBytes(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf8.elementsEqual(rhs.utf8)
    }

    private static func isExistingFile(_ error: any Error) -> Bool {
        if let error = error as? CocoaError {
            return error.code == .fileWriteFileExists
        }
        return (error as? POSIXError)?.code == .EEXIST
    }

    // Returns false when the name is already taken
    private func createPlaceholder(at url: URL) throws(StoreError) -> Bool {
        do {
            try Data().write(to: url, options: .withoutOverwriting)
            return true
        } catch  where Self.isExistingFile(error) {
            return false
        } catch {
            throw .io(url, reason: "create file")
        }
    }

    // Only a placeholder nobody wrote into may go. Its size tells, even when its content cannot be read
    private func removeIfEmpty(_ url: URL) {
        // Attributes that cannot be read leave the file in place, which loses nothing
        let itemAttributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard itemAttributes?[.type] as? FileAttributeType == .typeRegular,
            (itemAttributes?[.size] as? NSNumber)?.int64Value == 0
        else {
            return
        }
        // A leftover empty placeholder holds no text, so failing to remove it loses nothing
        try? FileManager.default.removeItem(at: url)
    }

    // Returns false when `destination` exists. `source` is the note being moved, reported when it is gone
    private func rename(_ item: URL, to destination: URL, source: NotePath) throws(StoreError) -> Bool {
        do {
            try renameItem(item, destination)
            return true
        } catch  where Self.isExistingFile(error) {
            return false
        } catch  where Self.isMissingFile(error) {
            throw .notFound(source)
        } catch {
            throw .io(item, reason: "move file")
        }
    }

    // Some volumes report a case- or normalisation-only rename as an existing destination; going through a hidden
    // temporary name in the same folder renames the file without replacing anything
    private func respell(_ source: URL, to destination: URL, target: NotePath) throws(StoreError) {
        let temporary = source.deletingLastPathComponent()
            .appending(component: Self.makeTemporaryName(), directoryHint: .notDirectory)
        do {
            try renameItem(source, temporary)
        } catch {
            throw .io(source, reason: "move file")
        }
        do {
            try renameItem(temporary, destination)
        } catch {
            // Putting the note back under its old name is best effort; if it fails the note stays under the
            // hidden name, intact
            try? renameItem(temporary, source)
            throw Self.isExistingFile(error) ? .nameTaken(target) : .io(source, reason: "move file")
        }
    }

    private func isInsideRoot(_ url: URL) -> Bool {
        Self.components(of: url).starts(with: Self.components(of: root))
    }

    private func removeReplacementDirectory(_ directory: URL, targetFolder: URL) {
        let directoryComponents = Self.components(of: directory)
        // Never remove the target's own folder or one of its ancestors
        guard !Self.components(of: targetFolder).starts(with: directoryComponents) else {
            return
        }
        // Only an empty directory may go, so no file of the user's or of another writer sharing the directory is ever
        // removed. A listing that fails keeps the directory, which loses nothing
        guard (try? Self.entryNames(in: directory))?.isEmpty == true else {
            return
        }
        // A leftover replacement directory is empty, and outside the root it is never scanned
        try? FileManager.default.removeItem(at: directory)
    }

    private static func components(of url: URL) -> [String] {
        url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
    }
}
