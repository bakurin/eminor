#if os(macOS)
    import EMinorCore
    import Foundation

    extension EditorSession {
        // Asks for the notes that a scan or a batch listed as not downloaded, each once per folder, so a note whose
        // download was removed again stays in the cloud until it is opened. Requests run in order, apart from the
        // scan or batch that triggered them
        func requestDownloadsOfListedNotes(in listedStore: FolderStore) {
            let previous = downloadRequests
            downloadRequests = Task { [weak self] in
                await previous?.value
                guard let self, self.store === listedStore else {
                    return
                }
                let summaries = await listedStore.summaries()
                guard !Task.isCancelled, self.store === listedStore else {
                    return
                }
                let wanted = summaries.filter { !$0.isDownloaded && !self.requestedDownloads.contains($0.path) }
                    .map(\.path)
                guard !wanted.isEmpty else {
                    return
                }
                self.requestedDownloads.formUnion(wanted)
                // A refused request is not retried: the note is downloaded when it is opened
                _ = await listedStore.requestDownloads(among: wanted)
            }
        }

        // Opening asks regardless of earlier requests. A refusal means the file is not managed by iCloud, so the note
        // is read instead, which makes its provider download it, and checked again when the read returns
        func requestDownloadOfOpenedNote(_ path: NotePath, in openedStore: FolderStore) {
            requestedDownloads.insert(path)
            openedNoteDownloads[path]?.cancel()
            openedNoteDownloads[path] = Task { [weak self] in
                guard await !openedStore.requestDownloads(among: [path]).isEmpty else {
                    return
                }
                // The read cannot be interrupted, so a folder change only drops what follows it
                await openedStore.fetchContent(of: path)
                guard !Task.isCancelled, let self, self.store === openedStore,
                    case .downloading(let shown) = self.content,
                    shown == path
                else {
                    return
                }
                self.enqueue { await self.checkStep() }
            }
        }

        func cancelOpenedNoteDownloads() {
            for task in openedNoteDownloads.values {
                task.cancel()
            }
            openedNoteDownloads = [:]
        }
    }
#endif
