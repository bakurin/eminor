#if canImport(Darwin)
    import CoreServices
    import EMinorCore

    extension FolderWatcher {
        private static let rescanFlags = FSEventStreamEventFlags(
            kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged
                | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount
        )
        private static let contentFlags = FSEventStreamEventFlags(
            kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved
                | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemModified
                | kFSEventStreamEventFlagItemCloned
        )
        private static let metadataFlags = FSEventStreamEventFlags(
            kFSEventStreamEventFlagItemXattrMod | kFSEventStreamEventFlagItemFinderInfoMod
                | kFSEventStreamEventFlagItemChangeOwner | kFSEventStreamEventFlagItemInodeMetaMod
        )
        private static let structureFlags = FSEventStreamEventFlags(
            kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved
                | kFSEventStreamEventFlagItemRenamed
        )

        // Maps the raw FSEvents reports to events relative to the watched folder.
        //
        // Metadata-only changes of a file (extended attributes, Finder info, owner, inode times) are reported as
        // `.metadata` because iCloud may announce a new conflict version only that way, yet they never need a
        // re-read; a directory is reported only when it appears, disappears or moves, because its content
        // changes arrive as events for the files themselves.
        //
        // FSEvents can still deliver the creation of a folder made just before the stream started. When the folder
        // already existed at that point, its own structure events are dropped; losing or replacing the folder
        // arrives as a root-changed event instead.
        static func events(
            paths: [String],
            flags: [FSEventStreamEventFlags],
            rootPath: String,
            rootExisted: Bool = false
        ) -> [FolderEvent] {
            var result: [FolderEvent] = []
            for (path, flag) in zip(paths, flags) {
                let isFile = flag & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsFile) != 0
                let isDirectory = flag & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0
                if flag & rescanFlags != 0 || (isFile && isDirectory) {
                    result.append(FolderEvent(path: "", kind: .rescanRequired))
                    continue
                }
                guard let relative = relativePath(of: path, under: rootPath) else {
                    result.append(FolderEvent(path: "", kind: .rescanRequired))
                    continue
                }
                if isDirectory {
                    if relative.isEmpty && rootExisted {
                        continue
                    }
                    if flag & structureFlags != 0 {
                        result.append(FolderEvent(path: relative, kind: .directory))
                    }
                } else {
                    let isMetadataOnly = flag & contentFlags == 0 && flag & metadataFlags != 0
                    result.append(FolderEvent(path: relative, kind: isMetadataOnly ? .metadata : .file))
                }
            }
            return result
        }

        private static func relativePath(of path: String, under rootPath: String) -> String? {
            if path == rootPath {
                return ""
            }
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            guard path.hasPrefix(prefix) else {
                return nil
            }
            return String(path.dropFirst(prefix.count))
        }
    }
#endif
