import EMinorAppCore

extension CommandLineToolInstallError {
    var text: String {
        switch self {
        case .helperMissing:
            String(localized: "This copy of E Minor does not contain the command-line tool. Reinstall the app.")
        case .blocked:
            String(
                localized:
                    "A folder named eminor is in the way at \(CommandLineToolInstallation.displayLinkPath). Remove it and try again."
            )
        case .needsConfirmation:
            String(
                localized:
                    "\(CommandLineToolInstallation.displayLinkPath) already exists. Confirm replacing it and try again."
            )
        case .writeFailed:
            String(
                localized:
                    "The link could not be created in \(CommandLineToolInstallation.displayLinkFolder). Check that the folder is writable."
            )
        }
    }
}

extension CommandLineToolOccupant {
    var replacementText: String {
        switch self {
        case .file:
            String(
                localized:
                    "\(CommandLineToolInstallation.displayLinkPath) is a file, for example a copied release build."
            )
        case .link(let destination):
            String(localized: "\(CommandLineToolInstallation.displayLinkPath) is a link to \(destination).")
        }
    }
}
