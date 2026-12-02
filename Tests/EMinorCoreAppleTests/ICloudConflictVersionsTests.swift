#if canImport(Darwin)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    struct ICloudConflictVersionsTests {
        private let source = ICloudConflictVersions()

        @Test func localFileHasNoUnresolvedConflicts() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("a.md", "text\n", in: root)

                #expect(!source.hasUnresolvedConflicts(at: file))
            }
        }

        @Test func missingFileHasNoUnresolvedConflicts() async throws {
            try await withTemporaryRoot { root in
                #expect(!source.hasUnresolvedConflicts(at: root.appendingPathComponent("missing.md")))
            }
        }

        @Test func localFileResolvesWithoutCallingTheClosure() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("a.md", "text\n", in: root)
                let path = try NotePath("a.md")
                var calls = 0

                let report = try source.resolveConflictVersions(of: path, at: file) { _ in
                    calls += 1
                    return .keep
                }

                #expect(calls == 0)
                #expect(report == ConflictVersionReport(versionsWithoutLocalContents: 0))
            }
        }

        @Test func missingFileThrowsNotFound() async throws {
            try await withTemporaryRoot { root in
                let path = try NotePath("missing.md")

                #expect(throws: StoreError.notFound(path)) {
                    try source.resolveConflictVersions(of: path, at: root.appendingPathComponent("missing.md")) { _ in
                        .keep
                    }
                }
            }
        }
    }
#endif
