#if os(macOS)
    import EMinorTestSupport
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorAppCore

    struct CommandLineToolInstallationTests {
        private final class Prompts: Sendable {
            private let storage = Mutex<[CommandLineToolOccupant]>([])

            var occupants: [CommandLineToolOccupant] { storage.withLock { $0 } }

            func record(_ occupant: CommandLineToolOccupant) {
                storage.withLock { $0.append(occupant) }
            }
        }

        private struct Fixture {
            let home: URL
            let bundle: URL
            let link: URL

            init(root: URL) throws {
                home = root.appending(path: "home", directoryHint: .isDirectory)
                bundle = root.appending(path: "Applications/EMinor.app", directoryHint: .isDirectory)
                link = home.appending(path: CommandLineToolInstallation.linkPathInHome, directoryHint: .notDirectory)
                let helper = bundle.appending(
                    path: CommandLineToolInstallation.helperPathInBundle,
                    directoryHint: .notDirectory
                )
                try FileManager.default.createDirectory(
                    at: helper.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try #require(
                    FileManager.default.createFile(
                        atPath: helper.path,
                        contents: Data("#!/bin/sh\n".utf8),
                        attributes: [.posixPermissions: 0o755]
                    )
                )
            }

            var installation: CommandLineToolInstallation {
                CommandLineToolInstallation(bundleURL: bundle, homeDirectory: home)
            }

            func makeOccupant() throws {
                try FileManager.default.createDirectory(
                    at: link.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data("copy".utf8).write(to: link)
            }
        }

        @Test func linksTheBundledHelperUnderTheHomeDirectory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let result = try await fixture.installation.run { _ in
                    Issue.record("unexpected confirmation")
                    return false
                }
                #expect(result == .linked)
                let destination = try FileManager.default.destinationOfSymbolicLink(atPath: fixture.link.path)
                #expect(destination.hasSuffix("EMinor.app/Contents/Helpers/eminor"))
            }
        }

        @Test func replacesAnOccupantAfterConfirmation() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try fixture.makeOccupant()
                let prompts = Prompts()
                let result = try await fixture.installation.run { occupant in
                    prompts.record(occupant)
                    return true
                }
                #expect(result == .linked)
                #expect(prompts.occupants == [.file])
                #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: fixture.link.path)) != nil)
            }
        }

        @Test func leavesTheOccupantWhenConfirmationIsDeclined() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try fixture.makeOccupant()
                let result = try await fixture.installation.run { _ in false }
                #expect(result == nil)
                #expect(try Data(contentsOf: fixture.link) == Data("copy".utf8))
            }
        }

        @Test func reportsAnInstalledLinkWithoutAsking() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                _ = try await fixture.installation.run { _ in false }
                let result = try await fixture.installation.run { _ in
                    Issue.record("unexpected confirmation")
                    return false
                }
                #expect(result == .alreadyInstalled)
            }
        }

        @Test func throwsWhenTheBundleHasNoHelper() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try FileManager.default.removeItem(at: fixture.bundle)
                await #expect(throws: CommandLineToolInstallError.helperMissing) {
                    try await fixture.installation.run { _ in false }
                }
            }
        }
    }
#endif
