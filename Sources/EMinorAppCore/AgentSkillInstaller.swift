#if os(macOS)
    import Darwin
    import Foundation

    /// Copies the bundled agent skill into the skills folders of coding agents.
    struct AgentSkillInstaller: Sendable {
        private static let skillFileName = "SKILL.md"

        private let sourceURL: URL
        private let version: String
        private let makeStagingDirectory: @Sendable (URL) throws -> URL

        /// `makeStagingDirectory` is called once per target that passed inspection, after inspection, with the
        /// target's `skills/` folder, and returns a directory on the same volume that is not inside it.
        init(
            sourceURL: URL,
            version: String,
            makeStagingDirectory: @escaping @Sendable (URL) throws -> URL = Self.makeItemReplacementDirectory
        ) {
            self.sourceURL = sourceURL
            self.version = version
            self.makeStagingDirectory = makeStagingDirectory
        }

        @Sendable
        static func makeItemReplacementDirectory(appropriateFor skillsFolder: URL) throws -> URL {
            try FileManager.default.url(
                for: .itemReplacementDirectory,
                in: .userDomainMask,
                appropriateFor: skillsFolder,
                create: true
            )
        }

        /// Installs the skill into every target whose destination is absent or was written by this installer.
        ///
        /// A destination that is not ours is skipped and left untouched; a replaced copy stays intact when the
        /// replacement fails.
        func install(into targets: [AgentSkillTarget]) throws(AgentSkillInstallError) -> AgentSkillInstallReport {
            let markedSkill = try loadMarkedSkill()
            var installed: [AgentSkillTarget] = []
            var skipped: [AgentSkillSkip] = []
            for target in targets {
                if let reason = install(markedSkill, into: target) {
                    skipped.append(AgentSkillSkip(target: target, reason: reason))
                } else {
                    installed.append(target)
                }
            }
            return AgentSkillInstallReport(installed: installed, skipped: skipped)
        }

        /// Classifies the destination without following a link that sits there.
        func inspect(_ destination: URL) -> AgentSkillDestinationState {
            let fileManager = FileManager.default
            // A missing entry is the normal first-install case; any other failure is treated as an entry to leave alone
            guard let attributes = try? fileManager.attributesOfItem(atPath: destination.path) else {
                return .absent
            }
            guard attributes[.type] as? FileAttributeType == .typeDirectory else {
                return .foreign
            }
            let skillURL = destination.appending(component: Self.skillFileName, directoryHint: .notDirectory)
            // An unreadable or undecodable file means the folder is not one this installer wrote
            guard let data = try? Data(contentsOf: skillURL),
                let text = String(validating: data, as: UTF8.self),
                AgentSkillMarker.isMarked(text)
            else {
                return .foreign
            }
            return .ours
        }

        private func loadMarkedSkill() throws(AgentSkillInstallError) -> String {
            let fileManager = FileManager.default
            var isDirectory: ObjCBool = false
            var hasEnumerationError = false
            guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory), isDirectory.boolValue,
                let enumerator = fileManager.enumerator(
                    at: sourceURL,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [],
                    errorHandler: { _, _ in
                        hasEnumerationError = true
                        return false
                    }
                )
            else {
                throw .sourceMissing
            }
            for case let file as URL in enumerator {
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                    continue
                }
                // Reading every file up front makes an unreadable one fail the run before any target is touched
                guard (try? Data(contentsOf: file)) != nil else {
                    throw .sourceMissing
                }
            }
            guard !hasEnumerationError else {
                throw .sourceMissing
            }
            let skillURL = sourceURL.appending(component: Self.skillFileName, directoryHint: .notDirectory)
            guard let data = try? Data(contentsOf: skillURL), let text = String(validating: data, as: UTF8.self) else {
                throw .sourceMissing
            }
            return AgentSkillMarker.marked(text, version: version)
        }

        /// Returns the reason the target was skipped, or nil when the skill is in place.
        private func install(_ markedSkill: String, into target: AgentSkillTarget) -> AgentSkillSkipReason? {
            let state = inspect(target.destination)
            guard state != .foreign else {
                return .foreignSkill
            }
            let skillsFolder = target.destination.deletingLastPathComponent()
            let fileManager = FileManager.default
            do {
                try fileManager.createDirectory(at: skillsFolder, withIntermediateDirectories: true)
            } catch {
                return .writeFailed
            }
            let stagingDirectory: URL
            let staged: URL
            do {
                stagingDirectory = try makeStagingDirectory(skillsFolder)
                staged = stagingDirectory.appending(component: target.destination.lastPathComponent)
            } catch {
                return .writeFailed
            }
            var keepsStaging = false
            defer {
                if !keepsStaging {
                    // A leftover staging directory sits outside the skills folder and is harmless
                    try? fileManager.removeItem(at: stagingDirectory)
                }
            }
            do {
                try fileManager.copyItem(at: sourceURL, to: staged)
                try Data(markedSkill.utf8).write(
                    to: staged.appending(component: Self.skillFileName, directoryHint: .notDirectory)
                )
            } catch {
                return .writeFailed
            }
            switch state {
            case .absent:
                return placeNew(staged, at: target.destination)
            case .ours:
                return swap(staged, with: target.destination, keepsStaging: &keepsStaging)
            case .foreign:
                return .foreignSkill
            }
        }

        private func placeNew(_ staged: URL, at destination: URL) -> AgentSkillSkipReason? {
            if renamex_np(staged.path, destination.path, UInt32(RENAME_EXCL)) == 0 {
                return nil
            }
            // An entry that appeared after inspection is not ours to replace
            return errno == EEXIST ? .foreignSkill : .writeFailed
        }

        private func swap(_ staged: URL, with destination: URL, keepsStaging: inout Bool) -> AgentSkillSkipReason? {
            guard renamex_np(staged.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
                return .writeFailed
            }
            // After the swap the staged path holds what was at the destination
            guard inspect(staged) != .ours else {
                return nil
            }
            guard renamex_np(staged.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
                // The foreign item is inside the staging directory now and must not be deleted with it
                keepsStaging = true
                return .writeFailed
            }
            return .foreignSkill
        }
    }
#endif
