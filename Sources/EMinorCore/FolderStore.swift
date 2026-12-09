import Foundation

/// The notes under one notes root and an index of them.
///
/// A store serialises its file operations and index changes. Every read, write and move of a note file goes through
/// the `FileAccessCoordinating` it was created with, on a thread of the store's own: a coordinator that waits for
/// another process never holds a thread of the shared pool. Reading a note never writes it. Paths are resolved
/// against the disk: a path that differs from a file's name only in case or Unicode normalisation names that file,
/// and results carry the name as spelled on disk. Symbolic links inside the root are never followed.
public actor FolderStore {
    // A concrete type, so the generator can be passed `inout` to generic functions; an existential cannot be
    struct StoredGenerator: RandomNumberGenerator, Sendable {
        var base: any RandomNumberGenerator & Sendable

        mutating func next() -> UInt64 {
            base.next()
        }
    }

    private static let trashFolderName = ".trash"

    let operations: FileOperations
    let conflictVersions: any ConflictVersionSource
    let contentAvailability: any FileContentAvailability
    let scanner: FolderScanner
    let now: @Sendable () -> Date
    let timeZone: @Sendable () -> TimeZone
    var random: StoredGenerator
    var index = NoteIndex()
    var keptConflictVersions = KeptConflictVersions()
    nonisolated let executor = ThreadExecutor(name: "EMinor.FolderStore")

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    /// Creates a store for the notes folder at `root`; symbolic links in `root` itself are resolved once, here.
    ///
    /// The store reads the time only through `now`, the local time zone only through `timeZone`, and draws new ids
    /// from `random`. `conflictVersions` finds the versions a sync engine holds back; the default has none.
    /// `contentAvailability` tells which notes have no content on the device, which the store never reads unless a
    /// caller waits for the download; by default every note is local. The index is empty until ``scan()``.
    public init(
        root: URL,
        fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
        conflictVersions: some ConflictVersionSource = NoConflictVersions(),
        contentAvailability: some FileContentAvailability = LocalFileContent(),
        now: @escaping @Sendable () -> Date,
        timeZone: @escaping @Sendable () -> TimeZone,
        random: some RandomNumberGenerator & Sendable
    ) {
        let resolvedRoot = root.resolvingSymlinksInPath()
        operations = FileOperations(root: resolvedRoot, fileAccess: fileAccess)
        scanner = FolderScanner(root: resolvedRoot)
        self.conflictVersions = conflictVersions
        self.contentAvailability = contentAvailability
        self.now = now
        self.timeZone = timeZone
        self.random = StoredGenerator(base: random)
    }

    /// Reads every note under the root and replaces the index with the result.
    ///
    /// The first scan gives each duplicated `id` to the note created first; later scans keep the owners they find
    /// again.
    ///
    /// A note whose content cannot be read is listed with ``NoteSummary/isReadable`` `false` and keeps the `id` its
    /// path was indexed with; under a name it was not indexed with, as after a rename, it is listed without an `id`,
    /// so a readable copy can take the `id`. A note whose content is not on the device is listed the same way, with
    /// ``NoteSummary/isDownloaded`` `false`, and is never read.
    ///
    /// - Throws: `StoreError` when the root, a folder or a note's attributes cannot be read, `CancellationError`
    ///   when the task is cancelled. The index is unchanged then.
    public func scan() async throws {
        var summaries: [NoteSummary] = []
        for path in try scanner.scan() {
            try Task.checkCancellation()
            if let summary = try readSummary(at: path, lastIndexed: { _ in lastIndexed(of: [path]) }) {
                summaries.append(summary)
            }
        }
        index.replaceAll(with: summaries)
    }

    /// Every indexed note, sorted by path.
    public func summaries() -> [NoteSummary] {
        index.summaries()
    }

    /// The indexed note at exactly `path`, spelled as on disk.
    public func summary(at path: NotePath) -> NoteSummary? {
        index.summary(at: path)
    }

    /// The path of the indexed note that owns `id`.
    public func path(for id: NoteID) -> NotePath? {
        index.path(for: id)
    }

    /// Reads the note at `path` into the index again, or drops it from the index when it is gone.
    ///
    /// An indexed note whose name changed on disk only in case or normalisation is re-indexed under the new spelling
    /// and keeps its `id`. A note whose `id` is owned by an indexed path that was read from the same file, as after a
    /// rename, takes over that entry and keeps the `id`; any other file with an owned `id`, such as a copy, is a
    /// duplicate while the owner stays indexed. A note whose content cannot be read is listed with
    /// ``NoteSummary/isReadable`` `false` and keeps the `id` it was indexed with, also under a new path when its file
    /// was indexed under a path that no longer names it.
    ///
    /// - Throws: `StoreError.invalidPath` when a folder in `path` is a symbolic link; `StoreError.io` when a folder
    ///   or the file's attributes cannot be read.
    public func refresh(_ path: NotePath) throws(StoreError) {
        let diskPath = try canonical(path)
        try operations.checkFolder(diskPath.folderComponents)
        let spellings = try staleSpellings(of: diskPath)
        // A renamed note that cannot be read is known only by its file until its old path is dropped
        func lastIndexedEntry(of identity: FileIdentity?) throws(StoreError) -> LastIndexed? {
            let own = lastIndexed(of: [diskPath] + spellings)
            if let own, own.id != nil {
                return own
            }
            return try renamedEntry(identity: identity) ?? own
        }
        guard try isNoteFile(diskPath), let summary = try readSummary(at: diskPath, lastIndexed: lastIndexedEntry(of:))
        else {
            index.remove(diskPath)
            spellings.forEach { index.remove($0) }
            return
        }
        let replacedPaths = try stalePaths(
            of: diskPath,
            identity: summary.attributes.identity,
            id: summary.frontmatterID,
            spellings: spellings
        )
        reindex(summary, replacing: replacedPaths)
    }

    /// Reads the note at `path` for editing. The index is not changed.
    ///
    /// - Parameters:
    ///   - maximumSize: The largest file size in bytes to read; `nil` reads any size.
    ///   - waitingForDownload: Whether to wait for a note whose content is not on the device instead of failing.
    /// - Throws: `StoreError.notFound` when no note file exists at `path` (a symbolic link is not a note file);
    ///   `StoreError.invalidPath` when a folder in `path` is a symbolic link; `StoreError.tooLarge` when the file
    ///   exceeds `maximumSize`; `StoreError.invalidEncoding` when the file is not valid UTF-8; `StoreError.io` when
    ///   it cannot be read; `StoreError.notDownloaded` when `waitingForDownload` is `false` and the note's content is
    ///   not on the device.
    public func load(
        _ path: NotePath,
        maximumSize: Int? = nil,
        waitingForDownload: Bool
    ) throws(StoreError) -> LoadedNote {
        let diskPath = try existingNotePath(path)
        try requireLocalContent(at: diskPath, unlessWaiting: waitingForDownload)
        let (data, attributes) = try readFile(at: diskPath, maximumSize: maximumSize)
        return try loadedNote(at: diskPath, data: data, attributes: attributes)
    }

    /// Reads the file of a note loaded earlier and returns it as it is now on disk, or `nil` when its content is
    /// unchanged. The index is not changed.
    ///
    /// - Parameters:
    ///   - maximumSize: The largest file size in bytes to read; `nil` reads any size.
    ///   - waitingForDownload: Whether to wait for a note whose content is not on the device instead of failing.
    /// - Throws: `StoreError.notFound` when the file is gone; otherwise the errors of
    ///   `load(_:maximumSize:waitingForDownload:)`.
    public func changedVersion(
        of note: LoadedNote,
        maximumSize: Int? = nil,
        waitingForDownload: Bool
    ) throws(StoreError) -> LoadedNote? {
        let diskPath = try existingNotePath(note.path)
        try requireLocalContent(at: diskPath, unlessWaiting: waitingForDownload)
        let (data, attributes) = try readFile(at: diskPath, maximumSize: maximumSize)
        guard data != note.loadedBytes else {
            return nil
        }
        return try loadedNote(at: diskPath, data: data, attributes: attributes)
    }

    /// Writes an edited note and updates the index.
    ///
    /// A note that serialises to the content it was read with is not written, and is returned as is. Otherwise the
    /// save sets `updated` to the current time and adds a missing `id`, and a missing `created` from the note's
    /// effective `created`. A note whose `id` another file owns gets a new `id`. A note with invalid frontmatter is
    /// written with the block unchanged. The file is replaced only while it still holds the content the note was read
    /// or last written with.
    ///
    /// - Returns: The note as written, to be edited and saved again.
    /// - Throws: `StoreError.conflict` when the file changed since the note was read; `StoreError.notFound` when no
    ///   note file exists at the note's path any more; `StoreError.invalidPath` when a folder in the path is a
    ///   symbolic link; `StoreError.io` when the file cannot be read or written. Nothing is written then.
    public func save(_ note: LoadedNote) throws(StoreError) -> LoadedNote {
        guard Data(note.document.serialized().utf8) != note.loadedBytes else {
            return note
        }
        let replacedPaths = try replacedPaths(savingAt: note.path, id: note.document.metadata.id)
        return try write(preparedForSave(note, replacing: replacedPaths), of: note, replacing: replacedPaths)
    }

    /// Gives the note at `path` an `id` of its own and returns it.
    ///
    /// A note that has no `id`, or whose `id` another file owns, gets a new one and is saved: a missing `created` is
    /// added from the note's effective `created` and `updated` is set to the current time; the body is unchanged.
    /// A note that owns its `id` is returned as is and not written. The file is replaced only while it still holds
    /// the content it was read with.
    ///
    /// - Throws: `StoreError.frontmatterInvalid` when the note's frontmatter cannot be parsed;
    ///   `StoreError.conflict` when the file changed while it was being updated; `StoreError.notFound`,
    ///   `StoreError.invalidPath`, `StoreError.invalidEncoding` and `StoreError.io` as ``load(_:)`` and ``save(_:)``.
    ///   Nothing is written then.
    public func assignID(_ path: NotePath) throws(StoreError) -> NoteID {
        let note = try load(path, waitingForDownload: true)
        if case .invalid = note.document.frontmatterState {
            throw .frontmatterInvalid(note.path)
        }
        let replacedPaths = try replacedPaths(savingAt: note.path, id: note.document.metadata.id)
        if let id = note.document.metadata.id,
            !savingAssignsNewID(note.document, at: note.path, replacing: replacedPaths)
        {
            return id
        }
        let saved = try write(preparedForSave(note, replacing: replacedPaths), of: note, replacing: replacedPaths)
        guard let id = saved.document.metadata.id else {
            preconditionFailure("A note with valid or absent frontmatter has an id once prepared for saving")
        }
        return id
    }

    /// Writes a new note with `body` into `folder` and adds it to the index.
    ///
    /// `body` is always the note's body: text in it that looks like frontmatter stays body, and its line breaks are
    /// written as LF. The note gets a new `id`, `tags`, and `created` and `updated` set to the current time. Its
    /// filename is the slug of its title, or of the current local time when it has none, with the first free suffix
    /// (`-2`, `-3`, …); a name that differs from an existing one only in case or normalisation counts as taken. The
    /// folder (`""` for the root) is created when missing. Another file is never replaced.
    ///
    /// - Returns: The note as written, to be edited and saved.
    /// - Throws: `StoreError.invalidPath` when `folder` is not a valid folder or one of its folders is a symbolic
    ///   link; `StoreError.io` when the folder or the file cannot be created, or no free name is found.
    public func create(body: String, folder: String = "", tags: [Tag] = []) throws(StoreError) -> LoadedNote {
        let folderComponents = try preparedFolder(NotePath.validatedFolderComponents(folder))
        let moment = now()
        let document = newDocument(body: body, tags: tags, at: moment)
        let data = Data(document.serialized().utf8)
        let slug = Slug.make(title: document.title(fallback: ""), createdAt: moment, timeZone: timeZone())
        let filename = try operations.claim(
            Slug.candidates(for: slug).lazy.map(NotePath.filename(stem:)),
            in: operations.folderURL(folderComponents),
            data: data
        )
        let path = try NotePath(folder: folderComponents.joined(separator: "/"), filename: filename)
        // The note is written by now, so a file whose attributes cannot be read only stays out of the index until the
        // next refresh rather than failing the create
        if let attributes = try? operations.attributes(of: path) {
            index.upsert(NoteSummary(path: path, document: document, attributes: attributes, isEmptyFile: data.isEmpty))
        }
        return LoadedNote(
            path: path,
            document: document,
            loadedBytes: data,
            effectiveCreated: document.metadata.created ?? Timestamp.truncated(moment)
        )
    }

    /// Moves or renames the note at `path` to `target` and updates the index; the note keeps its `id`.
    ///
    /// The file itself is moved, so its content and dates are unchanged. The target's folder is created when missing.
    /// A target that differs from the note's own name only in case or normalisation renames the note; any other name
    /// that differs from `target` only in case or normalisation counts as taken. Another file is never replaced, and
    /// no suffix is added.
    ///
    /// - Returns: The note's new path, spelled as on disk.
    /// - Throws: `StoreError.notFound` when no note file exists at `path`; `StoreError.nameTaken` when the target's
    ///   name is taken; `StoreError.invalidPath` when a folder in `path` or `target` is a symbolic link;
    ///   `StoreError.io` when the folder cannot be created or the file cannot be moved.
    public func move(_ path: NotePath, to target: NotePath) throws(StoreError) -> NotePath {
        let source = try existingNotePath(path)
        let indexedPaths = (index.summary(at: source) == nil ? [] : [source]) + (try staleSpellings(of: source))
        let targetFolder = try preparedFolder(target.folderComponents).joined(separator: "/")
        let filename: String
        do throws(StoreError) {
            filename = try operations.move(source, to: NotePath(folder: targetFolder, filename: target.filename))
        } catch .nameTaken {
            throw .nameTaken(target)
        }
        let moved = try NotePath(folder: targetFolder, filename: filename)
        guard moved != source else {
            return moved
        }
        // The note is moved by now, so a file that cannot be read again only leaves the index until the next refresh
        // rather than failing the move
        if let summary = try? readSummary(at: moved, lastIndexed: { _ in lastIndexed(of: indexedPaths) }) {
            reindex(summary, replacing: indexedPaths)
        } else {
            indexedPaths.forEach { index.remove($0) }
        }
        return moved
    }

    /// Moves the note at `path` into the trash and removes it from the index.
    ///
    /// The note goes to `.trash/<folder>/<filename>` under the root. When that name is taken in the trash, ignoring
    /// case and normalisation, the first free suffix is added (`acme-2.md`, `acme-3.md`, …). Nothing in the trash is
    /// replaced or purged. When another file carries the note's `id`, that file takes the `id` over.
    ///
    /// - Returns: The URL of the note in the trash.
    /// - Throws: `StoreError.notFound` when no note file exists at `path`; `StoreError.invalidPath` when a folder in
    ///   `path`, or in the trash, is a symbolic link; `StoreError.io` when the trash folder cannot be created, the
    ///   file cannot be moved, or no free name is found.
    public func trash(_ path: NotePath) throws(StoreError) -> URL {
        let source = try existingNotePath(path)
        let indexedPaths = [source] + (try staleSpellings(of: source))
        let folder = operations.folderURL(try preparedFolder([Self.trashFolderName] + source.folderComponents))
        let fileExtension = source.filenameExtension
        let filename = try operations.moveUnderFreeName(
            source,
            into: folder,
            candidates: Slug.candidates(for: source.filenameStem).lazy.map { $0 + fileExtension }
        )
        indexedPaths.forEach { index.remove($0) }
        return folder.appending(component: filename, directoryHint: .notDirectory)
    }

    /// Removes a note that holds no text, only while the file still has the bytes it was read with.
    ///
    /// The file is read inside one coordinated write, with other apps' pending edits flushed, and removed only when
    /// its bytes equal the note's `loadedBytes` and its body is empty after trimming whitespace. A file another
    /// writer changed, one whose bytes were never empty, and one that is gone are left alone. The removal is
    /// permanent and other file presenters are not told about it, so it is meant for a note created moments ago.
    ///
    /// - Returns: Whether the file was removed. The note then leaves the index.
    /// - Throws: `StoreError.invalidPath` when a folder in the note's path is a symbolic link; `StoreError.io` when
    ///   the file cannot be read or removed.
    public func discardIfEmpty(_ note: LoadedNote) throws(StoreError) -> Bool {
        let diskPath: NotePath
        do throws(StoreError) {
            diskPath = try existingNotePath(note.path)
        } catch .notFound {
            return false
        }
        guard diskPath == note.path else {
            return false
        }
        let loadedBytes = note.loadedBytes
        let hasRemoved = try operations.remove(note.path) { current in
            guard current == loadedBytes, let text = String(validating: current, as: UTF8.self) else {
                return false
            }
            return NoteDocument(text: text).body.allSatisfy(\.isWhitespace)
        }
        if hasRemoved {
            index.remove(note.path)
        }
        return hasRemoved
    }

    // MARK: Private helpers

    // The indexed paths that stand for the note saved at `path` with `id`
    func replacedPaths(savingAt path: NotePath, id: NoteID?) throws(StoreError) -> [NotePath] {
        // A file renamed by another app, even only in case, is not written under its new name
        guard try existingNotePath(path) == path else {
            throw .notFound(path)
        }
        return try stalePaths(
            of: path,
            identity: operations.attributes(of: path)?.identity,
            id: id,
            spellings: staleSpellings(of: path)
        )
    }

    // Writes `document` over the file `note` was read from and indexes it as the file the index knew under
    // `replacedPaths`
    func write(
        _ document: NoteDocument,
        of note: LoadedNote,
        replacing replacedPaths: [NotePath]
    ) throws(StoreError) -> LoadedNote {
        let data = Data(document.serialized().utf8)
        try operations.replace(note.path, ifContentsEqual: note.loadedBytes, with: data)
        // The note is written by now, so a file that vanished or whose attributes cannot be read only leaves the
        // index until the next refresh rather than failing the save
        if let attributes = try? operations.attributes(of: note.path) {
            reindex(
                NoteSummary(path: note.path, document: document, attributes: attributes, isEmptyFile: data.isEmpty),
                replacing: replacedPaths
            )
        } else {
            index.remove(note.path)
            replacedPaths.forEach { index.remove($0) }
        }
        return LoadedNote(
            path: note.path,
            document: document,
            loadedBytes: data,
            effectiveCreated: document.metadata.created ?? note.effectiveCreated
        )
    }

    // Expects an edited note
    func preparedForSave(_ note: LoadedNote, replacing replacedPaths: [NotePath]) -> NoteDocument {
        var document = note.document
        if case .invalid = document.frontmatterState {
            return document
        }
        let moment = now()
        do throws(NoteEditError) {
            if savingAssignsNewID(document, at: note.path, replacing: replacedPaths) {
                try document.assignNewID(NoteID.makeV7(at: Timestamp.truncated(moment), using: &random))
            }
            try document.prepareForSave(now: moment, created: note.effectiveCreated, random: &random)
        } catch {
            preconditionFailure("Metadata of a note with valid or absent frontmatter is always editable")
        }
        return document
    }

    // Whether saving `document` at `path` gives it a new id: it has none, or another file owns it. Ownership is
    // decided now, not when the note was loaded, so a copy whose owner is gone by now keeps the id. An owner among
    // `replacedPaths` is this note under an old name
    func savingAssignsNewID(
        _ document: NoteDocument,
        at path: NotePath,
        replacing replacedPaths: [NotePath]
    ) -> Bool {
        guard let id = document.metadata.id else {
            return true
        }
        guard let owner = index.path(for: id) else {
            return false
        }
        return owner != path && !replacedPaths.contains(owner)
    }

    // One reading of the clock sets the id, `created` and `updated`
    private func newDocument(body: String, tags: [Tag], at moment: Date) -> NoteDocument {
        var document = NoteDocument(text: "")
        do throws(NoteEditError) {
            try document.setTags(tags)
            try document.prepareForSave(now: moment, created: nil, random: &random)
        } catch {
            preconditionFailure("A new note has editable frontmatter")
        }
        // Assigned rather than parsed, so piping an existing note never copies its id
        document.body = body
        return document
    }

    // Expects validated components. Returns them as spelled on disk, after creating the folder when missing
    private func preparedFolder(_ components: [String]) throws(StoreError) -> [String] {
        // Only folders below the root are ever created: a missing root, such as an unmounted volume, would otherwise
        // receive notes in a place nobody scans
        try operations.checkRoot()
        let diskComponents = try operations.canonicalComponents(components)
        try operations.checkFolder(diskComponents)
        guard try !operations.isDirectory(diskComponents) else {
            return diskComponents
        }
        try operations.createFolder(diskComponents)
        // A created folder can be stored in another normalisation than the one it was requested in
        return try operations.canonicalComponents(diskComponents)
    }

    // The note file `path` names, as spelled on disk
    func existingNotePath(_ path: NotePath) throws(StoreError) -> NotePath {
        let diskPath = try canonical(path)
        try operations.checkFolder(diskPath.folderComponents)
        guard try isNoteFile(diskPath) else {
            throw .notFound(path)
        }
        return diskPath
    }

    private func requireLocalContent(at path: NotePath, unlessWaiting waitingForDownload: Bool) throws(StoreError) {
        if !waitingForDownload && !contentAvailability.isContentLocal(at: operations.url(for: path)) {
            throw .notDownloaded(path)
        }
    }

    private func readFile(at path: NotePath, maximumSize: Int?) throws(StoreError) -> (Data, FileAttributes) {
        guard let data = try operations.read(path, maximumSize: maximumSize),
            let attributes = try operations.attributes(of: path)
        else {
            throw .notFound(path)
        }
        return (data, attributes)
    }

    private func loadedNote(at path: NotePath, data: Data, attributes: FileAttributes) throws(StoreError) -> LoadedNote
    {
        guard let text = String(validating: data, as: UTF8.self) else {
            throw .invalidEncoding(path)
        }
        let document = NoteDocument(text: text)
        return LoadedNote(
            path: path,
            document: document,
            loadedBytes: data,
            effectiveCreated: attributes.effectiveCreated(frontmatter: document.metadata.created)
        )
    }

    private func canonical(_ path: NotePath) throws(StoreError) -> NotePath {
        let components = try operations.canonicalComponents(path.folderComponents + [path.filename])
        return try NotePath(
            folder: components.dropLast().joined(separator: "/"),
            filename: components.last ?? path.filename
        )
    }

    // Indexed paths with nothing at them any more that spell the name of `diskPath` differently, as after a case-only
    // rename by another app
    private func staleSpellings(of diskPath: NotePath) throws(StoreError) -> [NotePath] {
        var result: [NotePath] = []
        for path in index.spellings(of: diskPath) where path != diskPath {
            if try notePathOnDisk(path) != path {
                result.append(path)
            }
        }
        return result
    }

    // The indexed paths that stand for the note at `diskPath`, the file `identity` with `id`: its stale `spellings`
    // and, as after a rename the index has not seen yet, the owner of `id` when the owner's entry was read from this
    // same file. The owner comes first
    private func stalePaths(
        of diskPath: NotePath,
        identity: FileIdentity?,
        id: NoteID?,
        spellings: [NotePath]
    ) throws(StoreError) -> [NotePath] {
        guard let id, let owner = index.path(for: id), owner != diskPath else {
            return spellings
        }
        if spellings.contains(owner) {
            return [owner] + spellings.filter { $0 != owner }
        }
        // A copy is another file, so it never takes the id this way
        guard try isFile(identity, renamedAwayFrom: owner) else {
            return spellings
        }
        return [owner] + spellings
    }

    // The id and pin carried by the indexed entry that was read from the file `identity` under a path that no longer
    // names that file, as after a rename the index has not seen yet
    private func renamedEntry(identity: FileIdentity?) throws(StoreError) -> LastIndexed? {
        for summary in index.summaries() {
            if try isFile(identity, renamedAwayFrom: summary.path) {
                return LastIndexed(id: summary.frontmatterID, isPinned: summary.isPinned)
            }
        }
        return nil
    }

    // Whether the entry at `path` was read from the file `identity` and `path` no longer names that file. A hard
    // link leaves `path` naming the same file
    private func isFile(_ identity: FileIdentity?, renamedAwayFrom path: NotePath) throws(StoreError) -> Bool {
        guard let identity, index.summary(at: path)?.attributes.identity == identity else {
            return false
        }
        return try operations.attributes(of: path)?.identity != identity
    }

    // The id and pin the first indexed entry among `paths` was read with, taken from one entry so they stay together
    private func lastIndexed(of paths: [NotePath]) -> LastIndexed? {
        paths.lazy.compactMap { self.index.summary(at: $0) }.first.map {
            LastIndexed(id: $0.frontmatterID, isPinned: $0.isPinned)
        }
    }

    // Indexes `summary` as the file the index knew under `replacedPaths`: the first hands over its entry and, when the
    // file still carries the same id, its id ownership; the others are dropped
    private func reindex(_ summary: NoteSummary, replacing replacedPaths: [NotePath]) {
        let previousPaths = replacedPaths.filter { $0 != summary.path }
        guard let first = previousPaths.first else {
            index.upsert(summary)
            return
        }
        index.move(from: first, to: summary)
        previousPaths.dropFirst().forEach { index.remove($0) }
    }

    // The path of the note file `path` names, as spelled on disk, or nil when there is none
    private func notePathOnDisk(_ path: NotePath) throws(StoreError) -> NotePath? {
        let diskPath = try canonical(path)
        return try isNoteFile(diskPath) ? diskPath : nil
    }

    // Expects a path spelled as on disk; symbolic links and folders are not note files
    func isNoteFile(_ path: NotePath) throws(StoreError) -> Bool {
        try operations.entryType(of: path) == .typeRegular
    }

    private struct LastIndexed {
        let id: NoteID?
        let isPinned: Bool
    }

    // Returns nil when the file disappeared before it could be read. A file whose content cannot be read is listed
    // as unreadable, so one such file never hides the other notes, and keeps the id `lastIndexed` gives for its file,
    // since the failure may pass and a copy must not take the id meanwhile. A note that is not downloaded also keeps
    // the pin; an unreadable one does not
    private func readSummary(
        at path: NotePath,
        lastIndexed: (FileIdentity?) throws(StoreError) -> LastIndexed?
    ) throws(StoreError) -> NoteSummary? {
        if !contentAvailability.isContentLocal(at: operations.url(for: path)) {
            guard let attributes = try operations.attributes(of: path) else {
                return nil
            }
            let last = try lastIndexed(attributes.identity)
            return NoteSummary(
                notDownloadedPath: path,
                attributes: attributes,
                id: last?.id,
                isPinned: last?.isPinned ?? false
            )
        }
        let data: Data?
        do throws(StoreError) {
            data = try operations.read(path)
        } catch {
            guard let attributes = try operations.attributes(of: path) else {
                return nil
            }
            return NoteSummary(
                unreadablePath: path,
                attributes: attributes,
                id: try lastIndexed(attributes.identity)?.id
            )
        }
        guard let data, let attributes = try operations.attributes(of: path) else {
            return nil
        }
        return NoteSummary(path: path, data: data, attributes: attributes)
    }
}
