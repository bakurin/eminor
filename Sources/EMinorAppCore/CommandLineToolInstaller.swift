#if os(macOS)
    import Darwin
    import Foundation

    /// Links the app bundle's `eminor` helper into a directory on the user's search path.
    public struct CommandLineToolInstaller: Sendable {
        private static let temporaryNameAttempts = 8
        private static let helperSuffix = ".app/\(CommandLineToolInstallation.helperPathInBundle)"

        private let helperURL: URL
        private let linkURL: URL

        public init(helperURL: URL, linkURL: URL) {
            self.helperURL = helperURL
            self.linkURL = linkURL
        }

        /// Classifies the link path without following a link that sits there.
        func inspect() -> CommandLineToolState {
            let fileManager = FileManager.default
            guard fileManager.isExecutableFile(atPath: helperURL.path) else {
                return .helperMissing
            }
            // A missing entry is the normal first-install case; other failures surface from `install` as a failed write
            guard let attributes = try? fileManager.attributesOfItem(atPath: linkURL.path) else {
                return .notInstalled
            }
            switch attributes[.type] as? FileAttributeType {
            case .typeSymbolicLink:
                return classifyLink(fileManager)
            case .typeRegular:
                return .occupied(.file)
            default:
                return .blocked
            }
        }

        /// Links the helper at the link path.
        ///
        /// An occupant that is not a link into an app bundle's helper is replaced only when it equals `confirmed`.
        /// The link appears atomically: an existing entry is never missing while the replacement is made.
        public func install(
            confirmedReplacing confirmed: CommandLineToolOccupant?,
            random: inout some RandomNumberGenerator
        ) throws(CommandLineToolInstallError) -> CommandLineToolInstallResult {
            switch inspect() {
            case .installed:
                return .alreadyInstalled
            case .helperMissing:
                throw .helperMissing
            case .blocked:
                throw .blocked
            case .occupied(let occupant):
                guard occupant == confirmed else {
                    throw .needsConfirmation(occupant)
                }
            case .notInstalled, .replaceable:
                break
            }
            try replaceLink(random: &random)
            return .linked
        }

        private func classifyLink(_ fileManager: FileManager) -> CommandLineToolState {
            // A link that cannot be read is treated like an entry the installer must not touch
            guard let destination = try? fileManager.destinationOfSymbolicLink(atPath: linkURL.path) else {
                return .blocked
            }
            let target = URL(fileURLWithPath: destination, relativeTo: linkURL.deletingLastPathComponent())
            // The app can be reached through a linked folder, such as /tmp for /private/tmp
            if target.resolvingSymlinksInPath().path == helperURL.resolvingSymlinksInPath().path {
                return .installed
            }
            if target.standardizedFileURL.path.hasSuffix(Self.helperSuffix) {
                return .replaceable
            }
            return .occupied(.link(destination))
        }

        private func replaceLink(random: inout some RandomNumberGenerator) throws(CommandLineToolInstallError) {
            let directory = linkURL.deletingLastPathComponent()
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                throw .writeFailed
            }
            let temporaryLink = try createTemporaryLink(in: directory, random: &random)
            // `FileManager.moveItem` refuses an existing destination, `rename` replaces it atomically
            guard rename(temporaryLink.path, linkURL.path) == 0 else {
                // The leftover temporary link is harmless when removal fails too; scanners skip the name
                try? FileManager.default.removeItem(at: temporaryLink)
                throw .writeFailed
            }
        }

        // A name left behind by an interrupted run is skipped rather than failing the installation
        private func createTemporaryLink(
            in directory: URL,
            random: inout some RandomNumberGenerator
        ) throws(CommandLineToolInstallError) -> URL {
            for _ in 0..<Self.temporaryNameAttempts {
                let candidate = directory.appending(
                    component: ".eminor-\(String(random.next(), radix: 16)).tmp",
                    directoryHint: .notDirectory
                )
                if symlink(helperURL.path, candidate.path) == 0 {
                    return candidate
                }
                guard errno == EEXIST else {
                    throw .writeFailed
                }
            }
            throw .writeFailed
        }
    }
#endif
