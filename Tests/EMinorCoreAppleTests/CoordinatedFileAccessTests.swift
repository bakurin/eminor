#if canImport(Darwin)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    struct CoordinatedFileAccessTests {
        enum Method: CaseIterable, Sendable {
            case reading
            case writing
            case moving
        }

        private static let fileAccess = CoordinatedFileAccess()

        @Test func readingRunsTheBodyOnceWithTheRequestedFile() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("a.md", "text\n", in: root)
                var calls: [URL] = []

                let contents = try Self.fileAccess.coordinateReading(at: file) { (url) throws(StoreError) -> String in
                    calls.append(url)
                    return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                }

                expectSameBytes(contents, "text\n")
                #expect(calls.map(\.standardizedFileURL) == [file.standardizedFileURL])
            }
        }

        @Test func writingRunsTheBodyOnceWithTheRequestedFile() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("a.md", "old\n", in: root)
                var calls: [URL] = []

                let written = try Self.fileAccess.coordinateWriting(at: file) { (url) throws(StoreError) -> Int in
                    calls.append(url)
                    do {
                        try Data("new\n".utf8).write(to: url)
                    } catch {
                        throw .io(url, reason: "write file")
                    }
                    return 4
                }

                #expect(written == 4)
                #expect(calls.map(\.standardizedFileURL) == [file.standardizedFileURL])
                expectSameBytes(try String(contentsOf: file, encoding: .utf8), "new\n")
            }
        }

        @Test func movingRunsTheBodyOnceAndMovesTheFile() async throws {
            try await withTemporaryRoot { root in
                let source = try writeNoteFile("a.md", "text\n", in: root)
                let target = root.appending(component: "b.md", directoryHint: .notDirectory)
                var calls: [[URL]] = []

                let moved = try Self.fileAccess.coordinateMoving(from: source, to: target) {
                    (from, to) throws(StoreError) -> Bool in
                    calls.append([from, to])
                    do {
                        try FileManager.default.moveItem(at: from, to: to)
                    } catch {
                        throw .io(from, reason: "move file")
                    }
                    return true
                }

                #expect(moved)
                #expect(
                    calls.map { $0.map(\.standardizedFileURL) } == [
                        [source.standardizedFileURL, target.standardizedFileURL]
                    ]
                )
                #expect(!FileManager.default.fileExists(atPath: source.path))
                expectSameBytes(try String(contentsOf: target, encoding: .utf8), "text\n")
            }
        }

        @Test func movingReportsABodyThatDidNotMoveAndLeavesBothFiles() async throws {
            try await withTemporaryRoot { root in
                let source = try writeNoteFile("a.md", "source\n", in: root)
                let target = try writeNoteFile("b.md", "target\n", in: root)
                var callCount = 0

                let moved = try Self.fileAccess.coordinateMoving(from: source, to: target) {
                    (_, _) throws(StoreError) -> Bool in
                    callCount += 1
                    return false
                }

                #expect(!moved)
                #expect(callCount == 1)
                expectSameBytes(try String(contentsOf: source, encoding: .utf8), "source\n")
                expectSameBytes(try String(contentsOf: target, encoding: .utf8), "target\n")
            }
        }

        @Test(arguments: Method.allCases)
        func aStoreErrorFromTheBodyComesOutUnchanged(method: Method) async throws {
            try await withTemporaryRoot { root in
                let source = try writeNoteFile("a.md", "text\n", in: root)
                let target = root.appending(component: "b.md", directoryHint: .notDirectory)
                let expected = StoreError.conflict(try NotePath("a.md"))
                var callCount = 0

                #expect(throws: expected) {
                    switch method {
                    case .reading:
                        try Self.fileAccess.coordinateReading(at: source) { (_) throws(StoreError) in
                            callCount += 1
                            throw expected
                        }
                    case .writing:
                        try Self.fileAccess.coordinateWriting(at: source) { (_) throws(StoreError) in
                            callCount += 1
                            throw expected
                        }
                    case .moving:
                        _ = try Self.fileAccess.coordinateMoving(from: source, to: target) {
                            (_, _) throws(StoreError) -> Bool in
                            callCount += 1
                            throw expected
                        }
                    }
                }
                #expect(callCount == 1)
                expectSameBytes(try String(contentsOf: source, encoding: .utf8), "text\n")
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func presentersHearOnlyOfMovesTheBodyMade() async throws {
            try await withTemporaryRoot { root in
                let source = try writeNoteFile("a.md", "text\n", in: root)
                let declined = root.appending(component: "b.md", directoryHint: .notDirectory)
                let target = root.appending(component: "c.md", directoryHint: .notDirectory)
                let presenter = RecordingFilePresenter(url: source)
                NSFileCoordinator.addFilePresenter(presenter)
                defer { NSFileCoordinator.removeFilePresenter(presenter) }

                let declinedMove = try Self.fileAccess.coordinateMoving(from: source, to: declined) {
                    (_, _) throws(StoreError) -> Bool in
                    false
                }
                let madeMove = try Self.fileAccess.coordinateMoving(from: source, to: target) {
                    (from, to) throws(StoreError) -> Bool in
                    do {
                        try FileManager.default.moveItem(at: from, to: to)
                    } catch {
                        throw .io(from, reason: "move file")
                    }
                    return true
                }

                #expect(!declinedMove)
                #expect(madeMove)
                // The presenter's queue is serial, so an announced declined move would arrive first
                var moves = presenter.moves.makeAsyncIterator()
                let firstMove = await moves.next()
                #expect(firstMove?.standardizedFileURL == target.standardizedFileURL)
            }
        }

        @Test func aCoordinationThatFailsIsAnIOErrorAndTheBodyNeverRuns() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("a.md", "text\n", in: root)
                let presenter = RecordingFilePresenter(url: file, refusesToSave: true)
                NSFileCoordinator.addFilePresenter(presenter)
                defer { NSFileCoordinator.removeFilePresenter(presenter) }
                var callCount = 0

                #expect(throws: StoreError.io(file, reason: "coordinate file access")) {
                    try Self.fileAccess.coordinateWriting(at: file) { (_) throws(StoreError) in
                        callCount += 1
                    }
                }
                #expect(callCount == 0)
                expectSameBytes(try String(contentsOf: file, encoding: .utf8), "text\n")
            }
        }

        @Test func aFolderStoreRunsEveryOperationThroughCoordination() async throws {
            try await withTemporaryRoot { root in
                let past = Date(timeIntervalSince1970: 1_700_000_000)
                try writeNoteFile(
                    "work/acme.md",
                    "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\n---\n# Acme\n\nbody\n",
                    in: root,
                    modified: past
                )
                try writeNoteFile("beta.md", "Beta\n", in: root, modified: past)
                try writeNoteFile(".trash/work/acme.md", "trashed earlier\n", in: root, modified: past)
                let store = FolderStore(
                    root: root,
                    fileAccess: Self.fileAccess,
                    now: { Date(timeIntervalSince1970: 4_102_444_800) },
                    timeZone: { .gmt },
                    random: SeededGenerator(seed: 1)
                )

                try await store.scan()
                #expect(await store.summaries().map(\.path.description) == ["beta.md", "work/acme.md"])

                var note = try await store.load(try NotePath("work/acme.md"))
                expectSameBytes(note.document.body, "# Acme\n\nbody\n")
                note.document.body = "# Acme\n\nedited\n"
                _ = try await store.save(note)
                let acmeText = try String(contentsOf: root.appending(path: "work/acme.md"), encoding: .utf8)
                #expect(acmeText.hasSuffix("# Acme\n\nedited\n"))

                let gamma = try await store.create(body: "# Gamma\n", folder: "projects")
                #expect(gamma.path == (try NotePath("projects/gamma.md")))

                let archived = try await store.move(gamma.path, to: try NotePath("archive/gamma.md"))
                #expect(archived == (try NotePath("archive/gamma.md")))

                let renamed = try await store.move(archived, to: try NotePath("archive/Gamma.md"))
                #expect(renamed == (try NotePath("archive/Gamma.md")))
                #expect(try entryNames(in: root.appending(path: "archive")) == ["Gamma.md"])

                let trashURL = try await store.trash(try NotePath("work/acme.md"))
                #expect(
                    trashURL.standardizedFileURL == root.appending(path: ".trash/work/acme-2.md").standardizedFileURL
                )
                #expect(try entryNames(in: root.appending(path: ".trash/work")) == ["acme-2.md", "acme.md"])
                let trashedText = try String(contentsOf: trashURL, encoding: .utf8)
                #expect(trashedText.hasSuffix("# Acme\n\nedited\n"))
                expectSameBytes(
                    try String(contentsOf: root.appending(path: ".trash/work/acme.md"), encoding: .utf8),
                    "trashed earlier\n"
                )
                #expect(await store.summaries().map(\.path.description) == ["archive/Gamma.md", "beta.md"])
            }
        }

        // MARK: Helpers

        // Names as spelled on disk, so a case-only rename shows up even on a case-insensitive volume
        private func entryNames(in folder: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        }
    }
#endif
