import Foundation

extension FolderStore {
    /// The problems in the notes folder: the index as last scanned, plus the leftover temporary files on disk now.
    ///
    /// Works on the index, so call ``scan()`` first. Nothing is written.
    ///
    /// - Throws: `StoreError` when the root or a folder cannot be listed; `CancellationError` when the task is
    ///   cancelled.
    public func diagnose() async throws -> DoctorReport {
        let temporaryFiles = try scanner.temporaryFiles()
        return DoctorReport(summaries: summaries(), temporaryFiles: temporaryFiles)
    }
}
