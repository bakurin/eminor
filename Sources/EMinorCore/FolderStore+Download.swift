import Foundation

extension FolderStore {
    /// Asks the file provider to download each note in `paths` and returns the ones whose request it refused.
    ///
    /// Returns promptly and runs on a thread of its own, so neither the store's actor nor the shared pool waits for
    /// the provider; a cancelled call stops after the current path and returns the refusals so far.
    public nonisolated func requestDownloads(among paths: [NotePath]) async -> [NotePath] {
        let executor = ThreadExecutor(name: "EMinor.FolderStore.request")
        let operations = operations
        let contentAvailability = contentAvailability
        return await withTaskExecutorPreference(executor) {
            var refused: [NotePath] = []
            for path in paths {
                guard !Task.isCancelled else {
                    break
                }
                if !contentAvailability.requestDownload(at: operations.url(for: path)) {
                    refused.append(path)
                }
            }
            return refused
        }
    }

    /// Whether the content of the note at `path` is on the device. A missing note counts as local.
    public nonisolated func isContentLocal(of path: NotePath) -> Bool {
        contentAvailability.isContentLocal(at: operations.url(for: path))
    }

    /// Reads the note at `path` through file coordination and discards the bytes, which makes the file provider
    /// download it, and returns once the content has arrived.
    ///
    /// Runs on a thread of its own, so a long download holds neither the store's actor nor a thread of the shared
    /// pool.
    public nonisolated func fetchContent(of path: NotePath) async {
        let executor = ThreadExecutor(name: "EMinor.FolderStore.fetch")
        let operations = operations
        await withTaskExecutorPreference(executor) {
            // A failed read needs no handling here: the caller checks the file again and reports what it finds
            _ = try? operations.read(path)
        }
    }
}
