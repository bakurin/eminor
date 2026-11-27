#if os(macOS)
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct CommandLineToolInstallerTests {
        struct Fixture {
            let root: URL
            let helper: URL
            let binDirectory: URL
            let link: URL

            init(root: URL, createHelper: Bool = true) throws {
                self.root = root
                helper = try Self.makeHelper(in: root, app: "Applications/EMinor.app")
                if !createHelper {
                    try FileManager.default.removeItem(at: helper)
                }
                binDirectory = root.appending(path: "home/.local/bin", directoryHint: .isDirectory)
                link = binDirectory.appending(component: "eminor")
            }

            var installer: CommandLineToolInstaller {
                CommandLineToolInstaller(helperURL: helper, linkURL: link)
            }

            static func makeHelper(in root: URL, app: String, permissions: Int = 0o755) throws -> URL {
                let helper = root.appending(path: "\(app)/Contents/Helpers/eminor", directoryHint: .notDirectory)
                try FileManager.default.createDirectory(
                    at: helper.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let created = FileManager.default.createFile(
                    atPath: helper.path,
                    contents: Data("#!/bin/sh\n".utf8),
                    attributes: [.posixPermissions: permissions]
                )
                try #require(created)
                return helper
            }

            func prepareBin() throws {
                try FileManager.default.createDirectory(at: binDirectory, withIntermediateDirectories: true)
            }

            func makeElsewhere() throws {
                try FileManager.default.createDirectory(
                    at: root.appending(path: "elsewhere", directoryHint: .isDirectory),
                    withIntermediateDirectories: true
                )
                try Data().write(to: root.appending(path: "elsewhere/tool", directoryHint: .notDirectory))
            }

            func makeLink(to destination: String) throws {
                try prepareBin()
                try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: destination)
            }

            func install(confirming confirmed: CommandLineToolOccupant? = nil) throws(CommandLineToolInstallError)
                -> CommandLineToolInstallResult
            {
                var random = SeededGenerator(seed: 7)
                return try installer.install(confirmedReplacing: confirmed, random: &random)
            }

            func destination() throws -> String {
                try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
            }

            func leftovers() throws -> [String] {
                try FileManager.default.contentsOfDirectory(atPath: binDirectory.path)
                    .filter { $0.hasPrefix(".eminor-") }
            }
        }

        enum Setup: CaseIterable, CustomTestStringConvertible {
            case nothing
            case absoluteLink
            case relativeLink
            case linkThroughParentComponents
            case otherAppExisting
            case otherAppDangling
            case copiedApp
            case regularFile
            case linkToSystemBinary
            case danglingElsewhere
            case linkToDirectory
            case directory
            case helperMissing
            case helperNotExecutable
            case linkThroughLinkedFolder

            var testDescription: String { "\(self)" }

            func expected(in root: URL) -> CommandLineToolState {
                switch self {
                case .nothing: .notInstalled
                case .absoluteLink, .relativeLink, .linkThroughParentComponents: .installed
                case .otherAppExisting, .otherAppDangling, .copiedApp: .replaceable
                case .regularFile: .occupied(.file)
                case .linkToSystemBinary: .occupied(.link(root.appending(path: "elsewhere/tool").path))
                case .danglingElsewhere: .occupied(.link("/nonexistent/eminor"))
                case .linkToDirectory: .occupied(.link(root.appending(path: "elsewhere").path))
                case .directory: .blocked
                case .helperMissing, .helperNotExecutable: .helperMissing
                case .linkThroughLinkedFolder: .installed
                }
            }

            func apply(to fixture: Fixture) throws {
                switch self {
                case .nothing:
                    break
                case .absoluteLink:
                    try fixture.makeLink(to: fixture.helper.path)
                case .relativeLink:
                    try fixture.makeLink(to: "../../../Applications/EMinor.app/Contents/Helpers/eminor")
                case .linkThroughParentComponents:
                    try fixture.makeLink(
                        to: fixture.root.path + "/Applications/Other/../EMinor.app/Contents/Helpers/eminor"
                    )
                case .otherAppExisting:
                    let other = try Fixture.makeHelper(in: fixture.root, app: "Elsewhere/EMinor.app")
                    try fixture.makeLink(to: other.path)
                case .otherAppDangling:
                    try fixture.makeLink(to: "/gone/EMinor.app/Contents/Helpers/eminor")
                case .copiedApp:
                    let copy = try Fixture.makeHelper(in: fixture.root, app: "Applications/EMinor copy.app")
                    try fixture.makeLink(to: copy.path)
                case .regularFile:
                    try fixture.prepareBin()
                    try Data("binary".utf8).write(to: fixture.link)
                case .linkToSystemBinary:
                    try fixture.makeElsewhere()
                    try fixture.makeLink(to: fixture.root.appending(path: "elsewhere/tool").path)
                case .danglingElsewhere:
                    try fixture.makeLink(to: "/nonexistent/eminor")
                case .linkToDirectory:
                    try fixture.makeElsewhere()
                    try fixture.makeLink(to: fixture.root.appending(path: "elsewhere").path)
                case .directory:
                    try FileManager.default.createDirectory(at: fixture.link, withIntermediateDirectories: true)
                case .helperMissing:
                    try FileManager.default.removeItem(at: fixture.helper)
                case .helperNotExecutable:
                    try FileManager.default.setAttributes(
                        [.posixPermissions: 0o644],
                        ofItemAtPath: fixture.helper.path
                    )
                case .linkThroughLinkedFolder:
                    let alias = fixture.root.appending(path: "alias", directoryHint: .notDirectory)
                    try FileManager.default.createSymbolicLink(
                        at: alias,
                        withDestinationURL: fixture.root.appending(path: "Applications", directoryHint: .isDirectory)
                    )
                    try fixture.makeLink(to: alias.path + "/EMinor.app/Contents/Helpers/eminor")
                }
            }
        }

        @Test(arguments: Setup.allCases)
        func inspectClassifiesTheLinkPath(setup: Setup) async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try setup.apply(to: fixture)

                #expect(fixture.installer.inspect() == setup.expected(in: root))
            }
        }

        @Test func installCreatesTheDirectoryAndTheLink() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)

                #expect(try fixture.install() == .linked)

                #expect(try fixture.destination() == fixture.helper.path)
                #expect(try fixture.leftovers().isEmpty)
            }
        }

        @Test func installWorksThroughALinkedBinDirectory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let target = root.appending(path: "dotfiles/bin", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(
                    at: fixture.binDirectory.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.createSymbolicLink(at: fixture.binDirectory, withDestinationURL: target)

                #expect(try fixture.install() == .linked)

                let created = target.appending(component: "eminor")
                #expect(try FileManager.default.destinationOfSymbolicLink(atPath: created.path) == fixture.helper.path)
            }
        }

        @Test func installReportsAnExistingLinkWithoutWriting() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try fixture.makeLink(to: "../../../Applications/EMinor.app/Contents/Helpers/eminor")

                #expect(try fixture.install() == .alreadyInstalled)

                #expect(try fixture.destination() == "../../../Applications/EMinor.app/Contents/Helpers/eminor")
                #expect(try fixture.leftovers().isEmpty)
            }
        }

        @Test func installNamesTheTemporaryLinkFromTheInjectedRandom() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                var random = SeededGenerator(seed: 7)
                let name = ".eminor-\(String(random.next(), radix: 16)).tmp"
                try fixture.prepareBin()
                try Data("blocker".utf8).write(to: fixture.binDirectory.appending(component: name))
                var attempt = SeededGenerator(seed: 7)

                // The seeded name is taken, so the first attempt cannot be the one that succeeds
                _ = try fixture.installer.install(confirmedReplacing: nil, random: &attempt)

                #expect(try Data(contentsOf: fixture.binDirectory.appending(component: name)) == Data("blocker".utf8))
                #expect(try fixture.destination() == fixture.helper.path)
            }
        }

        @Test func installFailsWhenEveryTemporaryNameIsTaken() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try fixture.prepareBin()
                var random = SeededGenerator(seed: 7)
                for _ in 0..<8 {
                    let name = ".eminor-\(String(random.next(), radix: 16)).tmp"
                    try Data().write(to: fixture.binDirectory.appending(component: name))
                }

                #expect(throws: CommandLineToolInstallError.writeFailed) { try fixture.install() }

                #expect(!FileManager.default.fileExists(atPath: fixture.link.path))
            }
        }

        @Test func installWithoutAHelperCreatesNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root, createHelper: false)

                #expect(throws: CommandLineToolInstallError.helperMissing) { try fixture.install() }

                #expect(!FileManager.default.fileExists(atPath: fixture.binDirectory.path))
            }
        }

        @Test(arguments: [Setup.otherAppExisting, .otherAppDangling, .copiedApp])
        func installReplacesALinkIntoAnAppBundleWithoutConfirmation(setup: Setup) async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try setup.apply(to: fixture)

                #expect(try fixture.install() == .linked)

                #expect(try fixture.destination() == fixture.helper.path)
                #expect(try fixture.leftovers().isEmpty)
            }
        }

        @Test(arguments: [Setup.nothing, .otherAppDangling])
        func installIgnoresAConfirmationItDoesNotNeed(setup: Setup) async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try setup.apply(to: fixture)

                #expect(try fixture.install(confirming: .file) == .linked)

                #expect(try fixture.destination() == fixture.helper.path)
            }
        }

        @Test func installAsksBeforeReplacingAFileAndLeavesItUntouched() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.regularFile.apply(to: fixture)

                #expect(throws: CommandLineToolInstallError.needsConfirmation(.file)) { try fixture.install() }

                #expect(try Data(contentsOf: fixture.link) == Data("binary".utf8))
                #expect(try fixture.leftovers().isEmpty)
            }
        }

        @Test func installAsksBeforeReplacingALinkElsewhere() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.linkToSystemBinary.apply(to: fixture)
                let tool = root.appending(path: "elsewhere/tool").path

                #expect(throws: CommandLineToolInstallError.needsConfirmation(.link(tool))) {
                    try fixture.install()
                }

                #expect(try fixture.destination() == tool)
            }
        }

        @Test func installReplacesAConfirmedFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.regularFile.apply(to: fixture)

                #expect(try fixture.install(confirming: .file) == .linked)

                #expect(try fixture.destination() == fixture.helper.path)
                #expect(try fixture.leftovers().isEmpty)
            }
        }

        @Test func installReplacesAConfirmedLinkElsewhere() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.danglingElsewhere.apply(to: fixture)

                #expect(try fixture.install(confirming: .link("/nonexistent/eminor")) == .linked)

                #expect(try fixture.destination() == fixture.helper.path)
            }
        }

        @Test func installRejectsAConfirmationForADifferentOccupant() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.linkToSystemBinary.apply(to: fixture)
                let tool = root.appending(path: "elsewhere/tool").path

                #expect(throws: CommandLineToolInstallError.needsConfirmation(.link(tool))) {
                    try fixture.install(confirming: .file)
                }

                #expect(try fixture.destination() == tool)
            }
        }

        @Test func installReplacesALinkToADirectoryAndLeavesTheDirectory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let directory = root.appending(path: "somewhere", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try Data("keep".utf8).write(to: directory.appending(component: "note.txt"))
                try fixture.makeLink(to: directory.path)

                #expect(try fixture.install(confirming: .link(directory.path)) == .linked)

                #expect(try fixture.destination() == fixture.helper.path)
                #expect(try Data(contentsOf: directory.appending(component: "note.txt")) == Data("keep".utf8))
            }
        }

        @Test func installNeverReplacesADirectory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.directory.apply(to: fixture)

                #expect(throws: CommandLineToolInstallError.blocked) { try fixture.install(confirming: .file) }

                var isDirectory: ObjCBool = false
                #expect(FileManager.default.fileExists(atPath: fixture.link.path, isDirectory: &isDirectory))
                #expect(isDirectory.boolValue)
            }
        }

        @Test func installFailsWhenTheDotLocalFolderIsAFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let dotLocal = fixture.binDirectory.deletingLastPathComponent()
                try FileManager.default.createDirectory(
                    at: dotLocal.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data().write(to: dotLocal)

                #expect(throws: CommandLineToolInstallError.writeFailed) { try fixture.install() }
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func installKeepsTheOldLinkWhenTheDirectoryIsReadOnly() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Setup.otherAppDangling.apply(to: fixture)
                let before = try fixture.destination()
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o555],
                    ofItemAtPath: fixture.binDirectory.path
                )
                defer {
                    // Cleanup of the temporary root needs write access again
                    try? FileManager.default.setAttributes(
                        [.posixPermissions: 0o755],
                        ofItemAtPath: fixture.binDirectory.path
                    )
                }

                #expect(throws: CommandLineToolInstallError.writeFailed) { try fixture.install() }

                #expect(try fixture.destination() == before)
                #expect(try fixture.leftovers().isEmpty)
            }
        }
    }
#endif
