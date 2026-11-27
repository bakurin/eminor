import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct AppLauncherTests {
    @Test(
        arguments: [
            ("/Applications/EMinor.app/Contents/Helpers/eminor", "/Applications/EMinor.app"),
            ("/Users/me/Apps/EMinor copy.app/Contents/Helpers/eminor", "/Users/me/Apps/EMinor copy.app"),
        ])
    func launchesContainingBundle(executable: String, bundle: String) {
        let target = AppLauncher.launchTarget(executableURL: URL(filePath: executable))
        #expect(target == .bundle(URL(filePath: bundle, directoryHint: .isDirectory)))
    }

    @Test(
        arguments: [
            "/Users/me/src/.build/release/eminor",
            "/usr/local/bin/eminor",
            "/Applications/EMinor.app/Contents/MacOS/EMinor",
            "/Applications/EMinor.app/Contents/Helpers/other",
            "/.app/Contents/Helpers/eminor",
            "/Applications/EMinor.app/Contents/Helpers/eminor/more",
            "relative/eminor",
        ])
    func fallsBackToBundleID(executable: String) {
        #expect(AppLauncher.launchTarget(executableURL: URL(filePath: executable)) == .bundleID)
    }

    @Test func fallsBackToBundleIDWithoutExecutable() {
        #expect(AppLauncher.launchTarget(executableURL: nil) == .bundleID)
    }

    @Test func followsALinkToTheHelperToFindTheBundle() async throws {
        try await withTemporaryRoot { root in
            let helperDirectory = root.appending(path: "Apps/EMinor.app/Contents/Helpers", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: helperDirectory, withIntermediateDirectories: true)
            let helper = helperDirectory.appending(component: "eminor")
            try Data().write(to: helper)
            let bin = root.appending(path: "home/.local/bin", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let link = bin.appending(component: "eminor")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: helper)

            let target = AppLauncher.launchTarget(executableURL: link)

            let bundle = root.appending(path: "Apps/EMinor.app", directoryHint: .isDirectory)
            #expect(target == .bundle(bundle))
        }
    }

    @Test func opensABundleByPathAndTheAppByIdentifier() {
        let bundle = URL(filePath: "/Applications/EMinor.app", directoryHint: .isDirectory)

        #expect(AppLauncher.openArguments(for: .bundle(bundle)) == ["/Applications/EMinor.app"])
        #expect(AppLauncher.openArguments(for: .bundleID) == ["-b", "app.eminor.EMinor"])
    }
}
