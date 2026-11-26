import Foundation

// A path typed by the user, as a flag value or an environment variable
enum UserPath {
    // `~`, `~/…` and absolute paths are taken as written, a relative path starts at the current directory;
    // `~user/…` and an empty value are usage errors worded by the caller
    static func resolve(
        _ path: String,
        directoryHint: URL.DirectoryHint,
        emptyMessage: String,
        unsupportedMessage: String,
        context: CLIContext
    ) throws(CLIError) -> URL {
        // Compared by scalars, as the config file's rules are: a combining mark must not change which rule applies
        let scalars = path.unicodeScalars
        let url: URL
        if scalars.isEmpty {
            throw CLIError.usage(emptyMessage)
        } else if scalars.first == "~" {
            let rest = String(scalars.dropFirst())
            if rest.isEmpty || rest == "/" {
                url = context.homeDirectory
            } else if rest.unicodeScalars.first == "/" {
                url = context.homeDirectory.appending(
                    path: String(rest.unicodeScalars.dropFirst()),
                    directoryHint: directoryHint
                )
            } else {
                throw CLIError.usage(unsupportedMessage)
            }
        } else if scalars.first == "/" {
            url = URL(filePath: path, directoryHint: directoryHint)
        } else {
            url = context.currentDirectory.appending(path: path, directoryHint: directoryHint)
        }
        return url.standardizedFileURL
    }
}
