import EMinorCore
import Foundation

// The notes folder one invocation works on: from `--dir`, then `EMINOR_DIR`, then `notesDir` in the config file
struct NotesRoot: Sendable {
    enum Source: String, Sendable {
        case flag
        case environment = "env"
        case file
    }

    static let environmentVariable = "EMINOR_DIR"

    let url: URL
    let source: Source
    // The folder the store works in, with symbolic links resolved; paths reported relative to the root use it
    let resolvedURL: URL

    init(url: URL, source: Source) {
        self.url = url
        self.source = source
        resolvedURL = url.resolvingSymlinksInPath()
    }

    static func resolve(_ options: GlobalOptions, context: CLIContext, output: Output) throws(CLIError) -> NotesRoot {
        if let root = try override(options, context: context) {
            return root
        }
        guard let directory = try Settings.load(in: context, output: output).notesDirectory else {
            throw CLIError(
                code: .noNotesRoot,
                message: "no notes folder is set; pass --dir PATH, set \(environmentVariable), "
                    + "or run 'eminor config set notesDir PATH'"
            )
        }
        return NotesRoot(url: directory, source: .file)
    }

    // The root named by `--dir` or `EMINOR_DIR`, found without reading the config file
    static func override(_ options: GlobalOptions, context: CLIContext) throws(CLIError) -> NotesRoot? {
        if let path = options.directory {
            return NotesRoot(url: try directory(at: path, givenBy: "--dir", context: context), source: .flag)
        }
        if let path = context.environment[environmentVariable], !path.isEmpty {
            return NotesRoot(
                url: try directory(at: path, givenBy: environmentVariable, context: context),
                source: .environment
            )
        }
        return nil
    }

    // `url` as a path relative to the root, spelled as in `url`; the absolute path when it is not inside the root
    func relativePath(of url: URL) -> String {
        let rootComponents = resolvedURL.standardizedFileURL.pathComponents
        let components = url.standardizedFileURL.pathComponents
        guard components.count > rootComponents.count, components.starts(with: rootComponents) else {
            return url.path(percentEncoded: false)
        }
        return components.dropFirst(rootComponents.count).joined(separator: "/")
    }

    // For commands that need no index, such as creating a note
    func makeStore(context: CLIContext) -> FolderStore {
        let timeZone = context.timeZone
        return FolderStore(
            root: url,
            fileAccess: context.fileAccess,
            now: context.now,
            timeZone: { timeZone },
            random: context.makeRandom()
        )
    }

    func openStore(context: CLIContext) async throws(CLIError) -> FolderStore {
        let store = makeStore(context: context)
        do {
            try await store.scan()
        } catch {
            throw CLIError(thrown: error)
        }
        return store
    }

    // Unlike `notesDir` in the config file, a relative path is allowed: a CLI user expects `--dir .` to work
    private static func directory(at path: String, givenBy name: String, context: CLIContext) throws(CLIError) -> URL {
        // Compared by scalars, as the config file's rules are: a combining mark must not change which rule applies
        let scalars = path.unicodeScalars
        let directory: URL
        if scalars.isEmpty {
            throw CLIError.usage("\(name) needs a path; pass the notes folder, such as \(name) ~/Notes")
        } else if scalars.first == "~" {
            let rest = String(scalars.dropFirst())
            if rest.isEmpty || rest == "/" {
                directory = context.homeDirectory
            } else if rest.unicodeScalars.first == "/" {
                directory = context.homeDirectory.appending(
                    path: String(rest.unicodeScalars.dropFirst()),
                    directoryHint: .isDirectory
                )
            } else {
                throw CLIError.usage(
                    "'\(path)' given by \(name) is not a supported path; use ~, a path starting with ~/, "
                        + "an absolute path or a path relative to the current directory"
                )
            }
        } else if scalars.first == "/" {
            directory = URL(filePath: path, directoryHint: .isDirectory)
        } else {
            directory = context.currentDirectory.appending(path: path, directoryHint: .isDirectory)
        }
        return directory.standardizedFileURL
    }
}
