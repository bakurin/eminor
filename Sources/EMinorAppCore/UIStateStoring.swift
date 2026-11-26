#if os(macOS)
    /// Persists which note was open last in each notes folder.
    @MainActor
    public protocol UIStateStoring {
        /// The stored value for the folder, as written by the session.
        func lastNote(forFolder folderKey: String) -> String?

        func setLastNote(_ value: String?, forFolder folderKey: String)
    }
#endif
