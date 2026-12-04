#if os(macOS)
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct AboutCreditsTests {
        private static let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        private func setPermissions(_ mode: Int, _ root: URL, _ path: String) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: mode],
                ofItemAtPath: root.appending(path: path).path(percentEncoded: false)
            )
        }

        @Test func appLicenseIsTheTextOfLICENSE() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", "MIT text\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                expectSameBytes(try #require(credits.appLicense), "MIT text\n")
                #expect(credits.packages.isEmpty)
                #expect(credits.unreadablePaths.isEmpty)
            }
        }

        @Test func packagesAreOrderedByName() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/swift-markdown/LICENSE.txt", "markdown\n", in: root)
                try writeNoteFile("Licenses/swift-argument-parser/LICENSE.txt", "parser\n", in: root)
                try writeNoteFile("Licenses/swift-cmark/COPYING", "cmark\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.packages.map(\.name) == ["swift-argument-parser", "swift-cmark", "swift-markdown"])
            }
        }

        @Test func filesOfAPackageAreJoinedInNameOrderWithABlankLine() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/NOTICE.txt", "notice\n", in: root)
                try writeNoteFile("Licenses/pkg/LICENSE.txt", "license\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                expectSameBytes(try #require(credits.packages.first).text, "license\n\nnotice\n")
            }
        }

        @Test func aFileWithoutATrailingNewlineGetsOneBeforeJoining() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/A", "first", in: root)
                try writeNoteFile("Licenses/pkg/B", "second", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                expectSameBytes(try #require(credits.packages.first).text, "first\n\nsecond\n")
            }
        }

        @Test func missingLICENSEKeepsThePackages() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense == nil)
                #expect(credits.packages.map(\.name) == ["pkg"])
                #expect(credits.unreadablePaths.isEmpty)
            }
        }

        @Test func missingLicensesDirectoryGivesNoPackages() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", "text\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense != nil)
                #expect(credits.packages.isEmpty)
                #expect(credits.unreadablePaths.isEmpty)
            }
        }

        @Test func emptyResourcesDirectoryGivesNothing() async throws {
            try await withTemporaryRoot { root in
                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits == AboutCredits(appLicense: nil, packages: [], unreadablePaths: []))
            }
        }

        @Test func hiddenFilesAndFoldersAreIgnored() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/.git/LICENSE", "hidden folder\n", in: root)
                try writeNoteFile("Licenses/.DS_Store", "junk", in: root)
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)
                try writeNoteFile("Licenses/pkg/.DS_Store", "junk", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.packages.map(\.name) == ["pkg"])
                expectSameBytes(try #require(credits.packages.first).text, "text\n")
                #expect(credits.unreadablePaths.isEmpty)
            }
        }

        @Test func subdirectoriesInAPackageFolderAreIgnored() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)
                try writeNoteFile("Licenses/pkg/nested/LICENSE", "nested\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                expectSameBytes(try #require(credits.packages.first).text, "text\n")
            }
        }

        @Test func aPackageFolderWithoutFilesGetsNoEntry() async throws {
            try await withTemporaryRoot { root in
                try FileManager.default.createDirectory(
                    at: root.appending(path: "Licenses/empty", directoryHint: .isDirectory),
                    withIntermediateDirectories: true
                )
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.packages.map(\.name) == ["pkg"])
            }
        }

        @Test func aFileThatIsNotUTF8IsSkippedAndReported() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/BAD", Data([0xFF, 0xFE, 0x41]), in: root)
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)
                try writeNoteFile("LICENSE", Data([0xC3, 0x28]), in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense == nil)
                expectSameBytes(try #require(credits.packages.first).text, "text\n")
                #expect(credits.unreadablePaths.sorted() == ["LICENSE", "Licenses/pkg/BAD"])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func anUnreadableFileIsSkippedAndReported() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)
                try writeNoteFile("Licenses/pkg/NOTICE", "notice\n", in: root)
                defer { try? setPermissions(0o644, root, "Licenses/pkg/NOTICE") }
                try setPermissions(0o000, root, "Licenses/pkg/NOTICE")

                let credits = AboutCredits.load(resourcesDirectory: root)

                expectSameBytes(try #require(credits.packages.first).text, "text\n")
                #expect(credits.unreadablePaths == ["Licenses/pkg/NOTICE"])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func anUnreadableLICENSEIsReportedAndThePackagesRemain() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", "text\n", in: root)
                try writeNoteFile("Licenses/pkg/LICENSE", "pkg\n", in: root)
                defer { try? setPermissions(0o644, root, "LICENSE") }
                try setPermissions(0o000, root, "LICENSE")

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense == nil)
                #expect(credits.packages.map(\.name) == ["pkg"])
                #expect(credits.unreadablePaths == ["LICENSE"])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func anUnlistablePackageFolderIsReportedAndTheOthersRemain() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/locked/LICENSE", "locked\n", in: root)
                try writeNoteFile("Licenses/open/LICENSE", "open\n", in: root)
                defer { try? setPermissions(0o755, root, "Licenses/locked") }
                try setPermissions(0o000, root, "Licenses/locked")

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.packages.map(\.name) == ["open"])
                #expect(credits.unreadablePaths == ["Licenses/locked"])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func anUnlistableLicensesDirectoryIsReportedAndLICENSERemains() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", "text\n", in: root)
                try writeNoteFile("Licenses/pkg/LICENSE", "pkg\n", in: root)
                defer { try? setPermissions(0o755, root, "Licenses") }
                try setPermissions(0o000, root, "Licenses")

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense != nil)
                #expect(credits.packages.isEmpty)
                #expect(credits.unreadablePaths == ["Licenses"])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aLICENSEThatCannotBeExaminedIsReported() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", "text\n", in: root)
                defer { try? setPermissions(0o755, root, "") }
                try setPermissions(0o000, root, "")

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense == nil)
                #expect(credits.unreadablePaths.contains("LICENSE"))
            }
        }

        @Test func symlinkedPackageFoldersAndFilesAreIgnoredWithoutReports() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/pkg/LICENSE", "text\n", in: root)
                try writeNoteFile("elsewhere/LICENSE", "linked folder\n", in: root)
                try writeNoteFile("elsewhere/file", "linked file\n", in: root)
                try writeNoteFile("target", "linked LICENSE\n", in: root)
                let fileManager = FileManager.default
                try fileManager.createSymbolicLink(
                    at: root.appending(path: "Licenses/linked"),
                    withDestinationURL: root.appending(path: "elsewhere")
                )
                try fileManager.createSymbolicLink(
                    at: root.appending(path: "Licenses/pkg/NOTICE"),
                    withDestinationURL: root.appending(path: "elsewhere/file")
                )
                try fileManager.createSymbolicLink(
                    at: root.appending(path: "LICENSE"),
                    withDestinationURL: root.appending(path: "target")
                )

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense == nil)
                #expect(credits.packages.map(\.name) == ["pkg"])
                expectSameBytes(try #require(credits.packages.first).text, "text\n")
                #expect(credits.unreadablePaths.isEmpty)
            }
        }

        @Test func aLicensesFileInsteadOfADirectoryIsReported() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", "text\n", in: root)
                try writeNoteFile("Licenses", "not a folder", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.appLicense != nil)
                #expect(credits.packages.isEmpty)
                #expect(credits.unreadablePaths == ["Licenses"])
            }
        }

        @Test func aPackageWhoseFilesAreAllUnreadableGetsNoEntryAndIsReported() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/bad/LICENSE", Data([0xFF, 0xFE]), in: root)
                try writeNoteFile("Licenses/good/LICENSE", "text\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.packages.map(\.name) == ["good"])
                #expect(credits.unreadablePaths == ["Licenses/bad/LICENSE"])
            }
        }

        @Test func emptyFilesContributeNothing() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("Licenses/blank/LICENSE", "", in: root)
                try writeNoteFile("Licenses/pkg/A", "", in: root)
                try writeNoteFile("Licenses/pkg/B", "text\n", in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                #expect(credits.packages.map(\.name) == ["pkg"])
                expectSameBytes(try #require(credits.packages.first).text, "text\n")
                #expect(credits.unreadablePaths.isEmpty)
            }
        }

        @Test func aByteOrderMarkIsKept() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("LICENSE", Data([0xEF, 0xBB, 0xBF] + Array("text\n".utf8)), in: root)

                let credits = AboutCredits.load(resourcesDirectory: root)

                expectSameBytes(try #require(credits.appLicense), "\u{FEFF}text\n")
            }
        }

        @Test func theRepositoryLicensesLoadWithoutProblems() throws {
            let licenses = Self.repositoryRoot.appending(path: "Licenses", directoryHint: .isDirectory)
            let folders = try FileManager.default.contentsOfDirectory(
                at: licenses,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: .skipsHiddenFiles
            )
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)

            let credits = AboutCredits.load(resourcesDirectory: Self.repositoryRoot)

            #expect(credits.appLicense != nil)
            #expect(!credits.packages.isEmpty)
            #expect(credits.packages.map(\.name) == folders.sorted())
            #expect(credits.unreadablePaths.isEmpty)
        }
    }
#endif
