import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

final class RecordingFileAccess: FileAccessCoordinating {
    enum Access: Equatable, Sendable {
        case reading(String)
        case writing(String)
        case moving(String, String)
    }

    private struct State {
        var accesses: [Access] = []
        var moveResults: [Bool] = []
        var hook: (@Sendable (Access) -> Void)?
    }

    private let state = Mutex(State())

    var accesses: [Access] {
        state.withLock { $0.accesses }
    }

    // Whether each coordinated move reported moving the file, in order; a move whose body threw reports nothing
    var moveResults: [Bool] {
        state.withLock { $0.moveResults }
    }

    // The hook runs inside every coordinated block before its body, as another writer would between a check and
    // the access
    func setHook(_ hook: (@Sendable (Access) -> Void)?) {
        state.withLock { $0.hook = hook }
    }

    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        enter(.reading(url.path))
        return try body(url)
    }

    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        enter(.writing(url.path))
        return try body(url)
    }

    func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        enter(.moving(source.path, target.path))
        let hasMoved = try body(source, target)
        state.withLock { $0.moveResults.append(hasMoved) }
        return hasMoved
    }

    private func enter(_ access: Access) {
        let hook = state.withLock { state in
            state.accesses.append(access)
            return state.hook
        }
        hook?(access)
    }
}

// A rename keeps the identity; a copy or a rewrite through a new file does not
func fileIdentity(_ url: URL) throws -> FileIdentity {
    try #require(try FileAttributes.read(at: url)?.identity)
}

// Sorted, so tests compare listings independently of the order the file system returns
func entries(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
}

// 2026-11-22T14:20:45Z
let fixedStoreNow = Date(timeIntervalSince1970: 1_795_357_245)

func makeStore(
    root: URL,
    fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
    conflictVersions: some ConflictVersionSource = NoConflictVersions(),
    contentAvailability: some FileContentAvailability = LocalFileContent(),
    now: @escaping @Sendable () -> Date = { fixedStoreNow },
    timeZone: @escaping @Sendable () -> TimeZone = { TimeZone(secondsFromGMT: 3600) ?? .gmt },
    seed: UInt64 = 1
) -> FolderStore {
    FolderStore(
        root: root,
        fileAccess: fileAccess,
        conflictVersions: conflictVersions,
        contentAvailability: contentAvailability,
        now: now,
        timeZone: timeZone,
        random: SeededGenerator(seed: seed)
    )
}

// Through POSIX because Foundation on Apple platforms stores new names decomposed (NFD), and fixtures need an exact
// NFC or NFD name
func createFile(_ relativePath: String, _ text: String, in root: URL) throws {
    let descriptor = open(root.path + "/" + relativePath, O_CREAT | O_TRUNC | O_WRONLY, 0o644)
    guard descriptor >= 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    defer { close(descriptor) }
    let bytes = Array(text.utf8)
    guard write(descriptor, bytes, bytes.count) == bytes.count else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

func createFolder(_ relativePath: String, in root: URL) throws {
    guard mkdir(root.path + "/" + relativePath, 0o755) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

func paths(_ descriptions: String...) throws -> [NotePath] {
    try descriptions.map { description in try NotePath(description) }
}

func tags(_ names: String...) throws -> [EMinorCore.Tag] {
    try names.map { name in try EMinorCore.Tag(name) }
}

func setPermissions(_ permissions: Int, of item: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: item.path)
}
