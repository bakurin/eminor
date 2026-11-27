#if os(macOS)
    import Foundation

    /// Installs the bundled `eminor` helper under `~/.local/bin`, asking before an unrelated entry is replaced.
    public struct CommandLineToolInstallation: Sendable {
        /// The helper's location inside an app bundle
        public static let helperPathInBundle = "Contents/Helpers/eminor"
        /// The link's location relative to the home directory
        public static let linkPathInHome = ".local/bin/eminor"
        /// The link's location as shown to the user
        public static let displayLinkPath = "~/\(linkPathInHome)"
        /// The link's folder as shown to the user
        public static let displayLinkFolder = "~/.local/bin"

        private let installer: CommandLineToolInstaller

        public init(bundleURL: URL, homeDirectory: URL) {
            installer = CommandLineToolInstaller(
                helperURL: bundleURL.appending(path: Self.helperPathInBundle, directoryHint: .notDirectory),
                linkURL: homeDirectory.appending(path: Self.linkPathInHome, directoryHint: .notDirectory)
            )
        }

        /// Links the helper, asking `confirm` before replacing an occupant that is not a link into an app bundle.
        ///
        /// File work runs off the calling actor. Returns `nil` when `confirm` declines.
        @concurrent
        public func run(
            confirm: @Sendable (CommandLineToolOccupant) async -> Bool
        ) async throws(CommandLineToolInstallError) -> CommandLineToolInstallResult? {
            var confirmed: CommandLineToolOccupant?
            var generator = SystemRandomNumberGenerator()
            while true {
                do {
                    return try installer.install(confirmedReplacing: confirmed, random: &generator)
                } catch .needsConfirmation(let occupant) {
                    guard await confirm(occupant) else {
                        return nil
                    }
                    confirmed = occupant
                } catch {
                    throw error
                }
            }
        }
    }
#endif
