#if os(macOS)
    import EMinorCore
    import Foundation

    /// Failures of first-launch notes folder preparation.
    public enum NotesFolderSetupError: Error, Equatable, Sendable {
        case couldNotCreate(URL)
    }

    /// First-launch choice of the notes folder.
    public enum NotesFolderSetup {
        /// The folder offered on first launch: `Notes` in iCloud Drive when it is available, otherwise `~/Notes`.
        public static func suggestedFolder(homeDirectory: URL) -> URL {
            let iCloudDrive = homeDirectory.appending(
                path: "Library/Mobile Documents/com~apple~CloudDocs",
                directoryHint: .isDirectory
            )
            if isDirectory(iCloudDrive) {
                return iCloudDrive.appending(path: "Notes", directoryHint: .isDirectory)
            }
            return homeDirectory.appending(path: "Notes", directoryHint: .isDirectory)
        }

        /// Creates the suggested folder when it is missing and returns it.
        public static func prepareSuggestedFolder(homeDirectory: URL) throws(NotesFolderSetupError) -> URL {
            let folder = suggestedFolder(homeDirectory: homeDirectory)
            if isDirectory(folder) {
                return folder
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                throw .couldNotCreate(folder)
            }
            return folder
        }

        /// Stores `folder` as `notesDir`, home-relative (`~/…`) when it lies inside the home directory.
        ///
        /// - Returns: The document as written.
        /// - Throws: The errors of ``ConfigStore/update(_:)``; an invalid or newer-version config file is not written.
        @discardableResult
        public static func choose(_ folder: URL, configStore: ConfigStore, homeDirectory: URL) throws -> ConfigFile {
            let value = storedPath(for: folder, homeDirectory: homeDirectory)
            return try configStore.update { file in
                try file.set(.notesDirectory, to: value)
            }
        }

        private static func storedPath(for folder: URL, homeDirectory: URL) -> String {
            let path = withoutTrailingSlash(folder.standardizedFileURL.path(percentEncoded: false))
            let homePrefix = withoutTrailingSlash(homeDirectory.standardizedFileURL.path(percentEncoded: false)) + "/"
            guard path.hasPrefix(homePrefix), path.count > homePrefix.count else {
                return path
            }
            return "~/" + path.dropFirst(homePrefix.count)
        }

        private static func withoutTrailingSlash(_ path: String) -> String {
            path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }

        private static func isDirectory(_ url: URL) -> Bool {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(
                atPath: url.path(percentEncoded: false),
                isDirectory: &isDirectory
            )
            return exists && isDirectory.boolValue
        }
    }
#endif
