import EMinorCore
import Foundation
import Synchronization

// A `ConflictVersionSource` that holds scripted versions per file path. Resolved versions disappear, unless
// `resolvesSilently` is set, which mimics a resolution that reports success but leaves the version in place
public final class FakeConflictVersions: ConflictVersionSource {
    public struct Version: Sendable {
        public var contents: Data
        public var modificationDate: Date?
        public var hasLocalContents: Bool

        public init(_ text: String, modificationDate: Date? = nil, hasLocalContents: Bool = true) {
            contents = Data(text.utf8)
            self.modificationDate = modificationDate
            self.hasLocalContents = hasLocalContents
        }

        public init(bytes: Data, modificationDate: Date? = nil) {
            contents = bytes
            self.modificationDate = modificationDate
            hasLocalContents = true
        }
    }

    private struct State {
        var versions: [String: [Version]] = [:]
        var resolvesSilently = false
        var lookups: [String] = []
        var resolutions: [String] = []
    }

    private let state = Mutex(State())

    public init() {}

    public var resolvesSilently: Bool {
        get { state.withLock { $0.resolvesSilently } }
        set { state.withLock { $0.resolvesSilently = newValue } }
    }

    // File paths looked up with `hasUnresolvedConflicts(at:)`, in order
    public var lookups: [String] {
        state.withLock { $0.lookups }
    }

    // File paths passed to `resolveConflictVersions`, in order
    public var resolutions: [String] {
        state.withLock { $0.resolutions }
    }

    public func setVersions(_ versions: [Version], at url: URL) {
        state.withLock { $0.versions[url.path] = versions }
    }

    public func unresolvedVersions(at url: URL) -> [Version] {
        state.withLock { $0.versions[url.path] ?? [] }
    }

    public func hasUnresolvedConflicts(at url: URL) -> Bool {
        state.withLock { state in
            state.lookups.append(url.path)
            return !(state.versions[url.path] ?? []).isEmpty
        }
    }

    public func resolveConflictVersions(
        of path: NotePath,
        at url: URL,
        keeping: (ConflictVersion) -> ConflictVersionDecision
    ) throws(StoreError) -> ConflictVersionReport {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw .notFound(path)
        }
        let (versions, resolvesSilently) = state.withLock { state in
            state.resolutions.append(url.path)
            return (state.versions[url.path] ?? [], state.resolvesSilently)
        }
        var remaining: [Version] = []
        var withoutContents = 0
        for version in versions {
            guard version.hasLocalContents else {
                withoutContents += 1
                remaining.append(version)
                continue
            }
            let decision = keeping(
                ConflictVersion(contents: version.contents, modificationDate: version.modificationDate)
            )
            if decision == .leave || resolvesSilently {
                remaining.append(version)
            }
        }
        state.withLock { $0.versions[url.path] = remaining }
        return ConflictVersionReport(versionsWithoutLocalContents: withoutContents)
    }
}
