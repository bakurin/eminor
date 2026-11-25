import Foundation
import Synchronization
import Testing

@testable import EMinorCore

// `String ==` treats canonically equivalent strings as equal, which hides normalisation and byte-level differences
func expectSameBytes(
    _ actual: String,
    _ expected: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(Array(actual.utf8) == Array(expected.utf8), sourceLocation: sourceLocation)
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    // SplitMix64: deterministic and good enough to make distinct values in tests
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

// Every file system test gets its own directory, so tests never touch the real notes folder and can run in parallel
func withTemporaryRoot<T>(
    isolation: isolated (any Actor)? = #isolation,
    _ body: (URL) async throws -> T
) async throws -> T {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory.appending(component: "eminor-tests-\(UUID().uuidString)")
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        // A leftover directory in the system temporary folder does not affect other tests
        try? fileManager.removeItem(at: directory)
    }
    return try await body(directory.resolvingSymlinksInPath())
}

// Some behaviour (two names differing only in case) exists only on case-sensitive volumes
let isTemporaryVolumeCaseSensitive: Bool = {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory.appending(component: "eminor-case-\(UUID().uuidString)")
    defer {
        // A leftover directory in the system temporary folder does not affect other tests
        try? fileManager.removeItem(at: directory)
    }
    // Failing to create the probe means file system tests fail anyway; reporting case-insensitive skips the rest
    guard (try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)) != nil,
        fileManager.createFile(atPath: directory.appending(component: "a").path, contents: Data())
    else {
        return false
    }
    return !fileManager.fileExists(atPath: directory.appending(component: "A").path)
}()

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
    now: @escaping @Sendable () -> Date = { fixedStoreNow },
    timeZone: @escaping @Sendable () -> TimeZone = { TimeZone(secondsFromGMT: 3600) ?? .gmt },
    seed: UInt64 = 1
) -> FolderStore {
    FolderStore(root: root, fileAccess: fileAccess, now: now, timeZone: timeZone, random: SeededGenerator(seed: seed))
}

// Creates missing folders. An explicit modification time keeps effective dates independent of the wall clock
@discardableResult
func writeNoteFile(_ relativePath: String, _ data: Data, in root: URL, modified: Date? = nil) throws -> URL {
    let file = root.appending(path: relativePath, directoryHint: .notDirectory)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
    if let modified {
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    }
    return file
}

@discardableResult
func writeNoteFile(_ relativePath: String, _ text: String, in root: URL, modified: Date? = nil) throws -> URL {
    try writeNoteFile(relativePath, Data(text.utf8), in: root, modified: modified)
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
