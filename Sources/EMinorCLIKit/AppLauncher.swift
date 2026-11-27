import Foundation

// Starts the app through Launch Services
enum AppLauncher {
    private static let bundleID = "app.eminor.EMinor"
    private static let bundleExtension = "app"
    private static let helperSuffix = "/Contents/Helpers/eminor"

    enum LaunchTarget: Equatable {
        case bundle(URL)
        case bundleID
    }

    // A CLI that runs from inside an app bundle starts that bundle, so the CLI and the app it starts are one build.
    // A link to the helper, such as ~/.local/bin/eminor, is followed to find the bundle
    static func launchTarget(executableURL: URL?) -> LaunchTarget {
        guard let path = executableURL?.resolvingSymlinksInPath().path, path.hasSuffix(helperSuffix) else {
            return .bundleID
        }
        let bundleURL = URL(filePath: String(path.dropLast(helperSuffix.count)), directoryHint: .isDirectory)
        guard bundleURL.pathExtension == bundleExtension,
            !bundleURL.deletingPathExtension().lastPathComponent.isEmpty
        else {
            return .bundleID
        }
        return .bundle(bundleURL)
    }

    static func openArguments(for target: LaunchTarget) -> [String] {
        switch target {
        case .bundle(let url):
            [url.path]
        case .bundleID:
            ["-b", bundleID]
        }
    }

    static func launch(_ target: LaunchTarget) async throws {
        #if os(macOS)
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/open")
            process.arguments = openArguments(for: target)
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let status: Int32 = try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
            guard status == 0 else {
                throw CocoaError(.fileNoSuchFile)
            }
        #else
            throw CocoaError(.featureUnsupported)
        #endif
    }
}
