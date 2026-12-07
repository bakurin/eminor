import EMinorCore
import Foundation
import Synchronization

// A `FileContentAvailability` that reports the URLs it is told to as not local and records download requests
public final class FakeContentAvailability: FileContentAvailability {
    private struct State {
        var nonLocal: Set<String> = []
        var requests: [String] = []
        var refusesRequests = false
    }

    private let state = Mutex(State())

    public init() {}

    public var refusesRequests: Bool {
        get { state.withLock { $0.refusesRequests } }
        set { state.withLock { $0.refusesRequests = newValue } }
    }

    // File paths passed to `requestDownload(at:)`, in order
    public var requests: [String] {
        state.withLock { $0.requests }
    }

    public func setLocal(_ isLocal: Bool, at url: URL) {
        state.withLock { state in
            if isLocal {
                state.nonLocal.remove(url.path)
            } else {
                state.nonLocal.insert(url.path)
            }
        }
    }

    public func isContentLocal(at url: URL) -> Bool {
        state.withLock { !$0.nonLocal.contains(url.path) }
    }

    public func requestDownload(at url: URL) -> Bool {
        state.withLock { state in
            state.requests.append(url.path)
            return !state.refusesRequests
        }
    }
}
