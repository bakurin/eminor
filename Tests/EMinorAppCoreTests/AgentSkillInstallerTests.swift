#if os(macOS)
    import EMinorTestSupport
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorAppCore

    struct AgentSkillInstallerTests {
        enum Occupant: CaseIterable, CustomTestStringConvertible {
            case nothing
            case markedFolder
            case unmarkedFolder
            case folderWithoutSkillFile
            case invalidUTF8
            case plainFile
            case danglingLink
            case linkToMarkedFolder

            var testDescription: String {
                switch self {
                case .nothing: "nothing"
                case .markedFolder: "marked folder"
                case .unmarkedFolder: "unmarked folder"
                case .folderWithoutSkillFile: "folder without SKILL.md"
                case .invalidUTF8: "SKILL.md that is not UTF-8"
                case .plainFile: "plain file"
                case .danglingLink: "dangling link"
                case .linkToMarkedFolder: "link to a marked folder"
                }
            }

            var expected: AgentSkillDestinationState {
                switch self {
                case .nothing: .absent
                case .markedFolder: .ours
                default: .foreign
                }
            }

            func create(at destination: URL, beside root: URL) throws {
                let fileManager = FileManager.default
                let marked = Data(AgentSkillMarker.marked("# Skill\n", version: "1.0").utf8)
                switch self {
                case .nothing:
                    break
                case .markedFolder:
                    try writeSkill(marked, in: destination)
                case .unmarkedFolder:
                    try writeSkill(Data("# Skill\n".utf8), in: destination)
                case .folderWithoutSkillFile:
                    try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
                case .invalidUTF8:
                    try writeSkill(Data([0xFF, 0xFE, 0x00]) + marked, in: destination)
                case .plainFile:
                    try fileManager.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try Data("x".utf8).write(to: destination)
                case .danglingLink:
                    try fileManager.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try fileManager.createSymbolicLink(
                        atPath: destination.path,
                        withDestinationPath: root.appending(path: "missing").path
                    )
                case .linkToMarkedFolder:
                    let target = root.appending(path: "elsewhere", directoryHint: .isDirectory)
                    try writeSkill(marked, in: target)
                    try fileManager.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: target.path)
                }
            }

            private func writeSkill(_ data: Data, in folder: URL) throws {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: folder.appending(component: "SKILL.md", directoryHint: .notDirectory))
            }
        }

        @Test(arguments: Occupant.allCases)
        func inspectClassifiesTheDestination(occupant: Occupant) async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "skills/eminor", directoryHint: .isDirectory)
                try occupant.create(at: destination, beside: root)
                let installer = AgentSkillInstaller(
                    sourceURL: root.appending(path: "source", directoryHint: .isDirectory),
                    version: "1.0",
                    makeStagingDirectory: { $0 }
                )
                #expect(installer.inspect(destination) == occupant.expected)
            }
        }

        final class StagingRecorder: Sendable {
            let parent: URL
            private let calls = Mutex<[URL]>([])
            private let hook: @Sendable () throws -> Void

            init(parent: URL, hook: @escaping @Sendable () throws -> Void = {}) {
                self.parent = parent
                self.hook = hook
            }

            var skillsFolders: [URL] { calls.withLock { $0 } }

            func make(_ skillsFolder: URL) throws -> URL {
                calls.withLock { $0.append(skillsFolder) }
                try hook()
                let directory = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                return directory
            }

            func leftovers() throws -> [String] {
                try FileManager.default.contentsOfDirectory(atPath: parent.path)
            }
        }

        struct Fixture {
            let root: URL
            let source: URL
            let stagingParent: URL
            let staging: StagingRecorder
            let installer: AgentSkillInstaller

            init(root: URL, hook: @escaping @Sendable () throws -> Void = {}) throws {
                self.root = root
                source = root.appending(path: "source", directoryHint: .isDirectory)
                stagingParent = root.appending(path: "staging", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: stagingParent, withIntermediateDirectories: true)
                try Data("# Skill\n".utf8).write(to: source.appending(component: "SKILL.md"))
                try Data("reference\n".utf8).write(to: source.appending(component: "reference.md"))
                let recorder = StagingRecorder(parent: stagingParent, hook: hook)
                staging = recorder
                installer = AgentSkillInstaller(
                    sourceURL: source,
                    version: "1.2",
                    makeStagingDirectory: { try recorder.make($0) }
                )
            }

            func target(_ name: String, agent: AgentSkillAgent = .claudeCode) -> AgentSkillTarget {
                AgentSkillTarget(
                    agent: agent,
                    destination: root.appending(path: "\(name)/skills/eminor", directoryHint: .isDirectory)
                )
            }
        }

        private static func read(_ url: URL) throws -> String {
            try String(contentsOf: url, encoding: .utf8)
        }

        @Test
        func freshInstallCopiesBothFilesAndMarksTheSkill() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let target = fixture.target("a")
                let report = try fixture.installer.install(into: [target])
                #expect(report == AgentSkillInstallReport(installed: [target], skipped: []))
                #expect(!report.needsAttention)
                expectSameBytes(try Self.read(target.destination.appending(component: "reference.md")), "reference\n")
                expectSameBytes(
                    try Self.read(target.destination.appending(component: "SKILL.md")),
                    "# Skill\n<!-- eminor-skill 1.2 -->\n"
                )
                #expect(try fixture.staging.leftovers().isEmpty)
            }
        }

        @Test
        func ourCopyIsReplacedAndStaleFilesAreGone() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let target = fixture.target("a")
                try Occupant.markedFolder.create(at: target.destination, beside: root)
                try Data("old".utf8).write(to: target.destination.appending(component: "stale.md"))
                let report = try fixture.installer.install(into: [target])
                #expect(report.installed == [target])
                let names = try FileManager.default.contentsOfDirectory(atPath: target.destination.path).sorted()
                #expect(names == ["SKILL.md", "reference.md"])
                expectSameBytes(
                    try Self.read(target.destination.appending(component: "SKILL.md")),
                    "# Skill\n<!-- eminor-skill 1.2 -->\n"
                )
                #expect(try fixture.staging.leftovers().isEmpty)
            }
        }

        @Test
        func twoTargetsAreBothInstalledAndMissingSkillsFolderIsCreated() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let targets = [fixture.target("a"), fixture.target("b", agent: .codex)]
                let report = try fixture.installer.install(into: targets)
                #expect(report.installed == targets)
                for target in targets {
                    #expect(
                        FileManager.default.fileExists(atPath: target.destination.appending(component: "SKILL.md").path)
                    )
                }
                #expect(fixture.staging.skillsFolders.count == 2)
            }
        }

        @Test
        func foreignOccupantIsSkippedUntouchedAndNeverStaged() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let foreign = fixture.target("a")
                let good = fixture.target("b", agent: .codex)
                try Occupant.unmarkedFolder.create(at: foreign.destination, beside: root)
                try Data("mine".utf8).write(to: foreign.destination.appending(component: "extra.md"))
                let report = try fixture.installer.install(into: [foreign, good])
                #expect(report.installed == [good])
                #expect(report.skipped == [AgentSkillSkip(target: foreign, reason: .foreignSkill)])
                #expect(report.needsAttention)
                expectSameBytes(try Self.read(foreign.destination.appending(component: "SKILL.md")), "# Skill\n")
                expectSameBytes(try Self.read(foreign.destination.appending(component: "extra.md")), "mine")
                #expect(fixture.staging.skillsFolders == [good.destination.deletingLastPathComponent()])
            }
        }

        @Test
        func stagingFailureSkipsTheTargetAndKeepsTheOldCopy() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let failing = AgentSkillInstaller(
                    sourceURL: fixture.source,
                    version: "1.2",
                    makeStagingDirectory: { _ in throw CocoaError(.fileWriteUnknown) }
                )
                let absent = fixture.target("a")
                let marked = fixture.target("b", agent: .codex)
                try Occupant.markedFolder.create(at: marked.destination, beside: root)
                let before = try Self.read(marked.destination.appending(component: "SKILL.md"))
                let report = try failing.install(into: [absent, marked])
                #expect(report.installed.isEmpty)
                #expect(
                    report.skipped == [
                        AgentSkillSkip(target: absent, reason: .writeFailed),
                        AgentSkillSkip(target: marked, reason: .writeFailed),
                    ]
                )
                #expect(!FileManager.default.fileExists(atPath: absent.destination.path))
                expectSameBytes(try Self.read(marked.destination.appending(component: "SKILL.md")), before)
            }
        }

        @Test
        func missingSourceFolderThrows() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try FileManager.default.removeItem(at: fixture.source)
                #expect(throws: AgentSkillInstallError.sourceMissing) {
                    try fixture.installer.install(into: [fixture.target("a")])
                }
            }
        }

        @Test
        func skillFileThatIsNotUTF8Throws() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                try Data([0xFF, 0xFE]).write(to: fixture.source.appending(component: "SKILL.md"))
                #expect(throws: AgentSkillInstallError.sourceMissing) {
                    try fixture.installer.install(into: [fixture.target("a")])
                }
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func unreadableSourceFileThrows() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let reference = fixture.source.appending(component: "reference.md")
                try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: reference.path)
                defer { restorePermissions(reference) }
                #expect(throws: AgentSkillInstallError.sourceMissing) {
                    try fixture.installer.install(into: [fixture.target("a")])
                }
                #expect(fixture.staging.skillsFolders.isEmpty)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func readOnlySkillsFolderLeavesTheOldCopyIntact() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let target = fixture.target("a")
                try Occupant.markedFolder.create(at: target.destination, beside: root)
                let skillsFolder = target.destination.deletingLastPathComponent()
                try makeReadOnly(skillsFolder)
                defer { restorePermissions(skillsFolder) }
                let report = try fixture.installer.install(into: [target])
                #expect(report.skipped == [AgentSkillSkip(target: target, reason: .writeFailed)])
                expectSameBytes(
                    try Self.read(target.destination.appending(component: "SKILL.md")),
                    AgentSkillMarker.marked("# Skill\n", version: "1.0")
                )
                #expect(try fixture.staging.leftovers().isEmpty)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func readOnlySkillsFolderCreatesNothingForAFreshInstall() async throws {
            try await withTemporaryRoot { root in
                let fixture = try Fixture(root: root)
                let target = fixture.target("a")
                let skillsFolder = target.destination.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: skillsFolder, withIntermediateDirectories: true)
                try makeReadOnly(skillsFolder)
                defer { restorePermissions(skillsFolder) }
                let report = try fixture.installer.install(into: [target])
                #expect(report.skipped == [AgentSkillSkip(target: target, reason: .writeFailed)])
                #expect(!FileManager.default.fileExists(atPath: target.destination.path))
                #expect(try fixture.staging.leftovers().isEmpty)
            }
        }

        @Test
        func foreignFolderThatReplacesOurCopyDuringStagingIsSwappedBack() async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "a/skills/eminor", directoryHint: .isDirectory)
                let fixture = try Fixture(root: root) {
                    try FileManager.default.removeItem(at: destination)
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    try Data("foreign".utf8).write(to: destination.appending(component: "SKILL.md"))
                }
                let target = fixture.target("a")
                try Occupant.markedFolder.create(at: target.destination, beside: root)
                let report = try fixture.installer.install(into: [target])
                #expect(report.skipped == [AgentSkillSkip(target: target, reason: .foreignSkill)])
                #expect(fixture.staging.skillsFolders.count == 1)
                expectSameBytes(try Self.read(destination.appending(component: "SKILL.md")), "foreign")
                #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["SKILL.md"])
                #expect(try fixture.staging.leftovers().isEmpty)
            }
        }

        @Test
        func folderCreatedAtAnAbsentDestinationDuringStagingIsLeftAlone() async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "a/skills/eminor", directoryHint: .isDirectory)
                let fixture = try Fixture(root: root) {
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    try Data("foreign".utf8).write(to: destination.appending(component: "SKILL.md"))
                }
                let target = fixture.target("a")
                let report = try fixture.installer.install(into: [target])
                #expect(report.skipped == [AgentSkillSkip(target: target, reason: .foreignSkill)])
                expectSameBytes(try Self.read(destination.appending(component: "SKILL.md")), "foreign")
                #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["SKILL.md"])
                #expect(try fixture.staging.leftovers().isEmpty)
            }
        }
    }
#endif
