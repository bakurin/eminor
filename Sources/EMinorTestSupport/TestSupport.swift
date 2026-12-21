import EMinorCore
import Foundation
import Testing

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

// `String ==` treats canonically equivalent strings as equal, which hides normalisation and byte-level differences
public func expectSameBytes(
    _ actual: String,
    _ expected: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(Array(actual.utf8) == Array(expected.utf8), sourceLocation: sourceLocation)
}

/// Compares optional results byte for byte; two `nil` values are the same
public func expectSameBytes(
    _ actual: String?,
    _ expected: String?,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(actual.map { Array($0.utf8) } == expected.map { Array($0.utf8) }, sourceLocation: sourceLocation)
}

public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    // SplitMix64: deterministic and good enough to make distinct values in tests
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

// Every file system test gets its own directory, so tests never touch the real notes folder and can run in parallel
public func withTemporaryRoot<T>(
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

// Unix socket paths are limited to about 100 bytes, which the system temporary folder usually exceeds
public func withShortTemporaryDirectory<T>(
    isolation: isolated (any Actor)? = #isolation,
    _ body: (URL) async throws -> T
) async throws -> T {
    var template = Array("/tmp/eminor-XXXXXX".utf8CString)
    guard let created = mkdtemp(&template) else {
        throw CocoaError(.fileWriteUnknown)
    }
    let directory = URL(fileURLWithPath: String(cString: created), isDirectory: true)
    defer {
        // A leftover directory under /tmp does not affect other tests
        try? FileManager.default.removeItem(at: directory)
    }
    return try await body(directory.resolvingSymlinksInPath())
}

// Some behaviour (two names differing only in case) exists only on case-sensitive volumes
public let isTemporaryVolumeCaseSensitive: Bool = {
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

// Creates missing folders. An explicit modification time keeps effective dates independent of the wall clock
@discardableResult
public func writeNoteFile(_ relativePath: String, _ data: Data, in root: URL, modified: Date? = nil) throws -> URL {
    let file = root.appending(path: relativePath, directoryHint: .notDirectory)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
    if let modified {
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    }
    return file
}

@discardableResult
public func writeNoteFile(_ relativePath: String, _ text: String, in root: URL, modified: Date? = nil) throws -> URL {
    try writeNoteFile(relativePath, Data(text.utf8), in: root, modified: modified)
}

public func readNoteFile(
    _ relativePath: String,
    in root: URL,
    sourceLocation: SourceLocation = #_sourceLocation
) throws -> String {
    let data = try Data(contentsOf: root.appending(path: relativePath, directoryHint: .notDirectory))
    return try #require(String(validating: data, as: UTF8.self), sourceLocation: sourceLocation)
}

public func noteFileExists(_ relativePath: String, in root: URL) -> Bool {
    FileManager.default.fileExists(atPath: root.appending(path: relativePath).path(percentEncoded: false))
}

extension FolderStore {
    // Test notes are always on the local disk, so tests read them without the download flag
    public func load(_ path: NotePath) throws(StoreError) -> LoadedNote {
        try load(path, waitingForDownload: true)
    }

    public func changedVersion(of note: LoadedNote) throws(StoreError) -> LoadedNote? {
        try changedVersion(of: note, waitingForDownload: true)
    }
}
