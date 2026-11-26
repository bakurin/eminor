import Foundation

// Starts the installed app through Launch Services
enum AppLauncher {
    private static let bundleID = "app.eminor.EMinor"

    static func launchInstalledApp() async throws {
        #if os(macOS)
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/open")
            process.arguments = ["-b", bundleID]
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
