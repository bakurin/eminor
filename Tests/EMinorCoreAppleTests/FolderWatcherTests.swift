#if canImport(Darwin)
    import CoreServices
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorCoreApple

    struct FolderWatcherTests {
        private final class Recorder: Sendable {
            private let received = Mutex<[FolderChange]>([])
            private let task = Mutex<Task<Void, Never>?>(nil)

            static func start(_ stream: AsyncStream<FolderChange>) -> Recorder {
                let recorder = Recorder()
                let consumer = Task {
                    for await change in stream {
                        recorder.received.withLock { $0.append(change) }
                    }
                }
                recorder.task.withLock { $0 = consumer }
                return recorder
            }

            var changes: [FolderChange] {
                received.withLock { $0 }
            }

            var reportedPaths: Set<NotePath> {
                changes.reduce(into: []) { paths, change in
                    if case .notes(let reported, _) = change {
                        paths.formUnion(reported)
                    }
                }
            }

            var reportedEverything: Bool {
                changes.contains(.everything)
            }

            func stop() {
                task.withLock { $0?.cancel() }
            }

            func wait(until condition: () -> Bool) async -> Bool {
                await FolderWatcherTests.wait(until: condition)
            }
        }

        private static func wait(until condition: () -> Bool) async -> Bool {
            let deadline = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < deadline {
                if condition() { return true }
                // A cancelled wait only shortens the polling, the final check still decides
                try? await Task.sleep(for: .milliseconds(20))
            }
            return condition()
        }

        private static func path(_ relativePath: String) throws -> NotePath {
            try NotePath(relativePath)
        }

        private static func write(_ text: String, to url: URL) throws {
            try Data(text.utf8).write(to: url)
        }

        private static func flags(_ values: Int...) -> FSEventStreamEventFlags {
            values.reduce(0) { $0 | FSEventStreamEventFlags($1) }
        }

        // MARK: Event mapping

        struct MappingCase: CustomTestStringConvertible, Sendable {
            let name: String
            let path: String
            let flags: FSEventStreamEventFlags
            let expected: [FolderEvent]

            var testDescription: String { name }
        }

        private static let mappingCases: [MappingCase] = [
            MappingCase(
                name: "created note",
                path: "/root/a.md",
                flags: flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemCreated),
                expected: [FolderEvent(path: "a.md", kind: .file)]
            ),
            MappingCase(
                name: "nested note",
                path: "/root/Work/a.md",
                flags: flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemModified),
                expected: [FolderEvent(path: "Work/a.md", kind: .file)]
            ),
            MappingCase(
                name: "extended attributes only",
                path: "/root/a.md",
                flags: flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemXattrMod),
                expected: [FolderEvent(path: "a.md", kind: .metadata)]
            ),
            MappingCase(
                name: "extended attributes with inode metadata",
                path: "/root/a.md",
                flags: flags(
                    kFSEventStreamEventFlagItemIsFile,
                    kFSEventStreamEventFlagItemXattrMod,
                    kFSEventStreamEventFlagItemInodeMetaMod
                ),
                expected: [FolderEvent(path: "a.md", kind: .metadata)]
            ),
            MappingCase(
                name: "inode metadata only",
                path: "/root/a.md",
                flags: flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemInodeMetaMod),
                expected: [FolderEvent(path: "a.md", kind: .metadata)]
            ),
            MappingCase(
                name: "inode metadata with a write",
                path: "/root/a.md",
                flags: flags(
                    kFSEventStreamEventFlagItemIsFile,
                    kFSEventStreamEventFlagItemModified,
                    kFSEventStreamEventFlagItemInodeMetaMod
                ),
                expected: [FolderEvent(path: "a.md", kind: .file)]
            ),
            MappingCase(
                name: "Finder info and owner only",
                path: "/root/a.md",
                flags: flags(
                    kFSEventStreamEventFlagItemIsFile,
                    kFSEventStreamEventFlagItemFinderInfoMod,
                    kFSEventStreamEventFlagItemChangeOwner
                ),
                expected: [FolderEvent(path: "a.md", kind: .metadata)]
            ),
            MappingCase(
                name: "directory extended attributes",
                path: "/root/Work",
                flags: flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemXattrMod),
                expected: []
            ),
            MappingCase(
                name: "extended attributes with a write",
                path: "/root/a.md",
                flags: flags(
                    kFSEventStreamEventFlagItemIsFile,
                    kFSEventStreamEventFlagItemXattrMod,
                    kFSEventStreamEventFlagItemModified
                ),
                expected: [FolderEvent(path: "a.md", kind: .file)]
            ),
            MappingCase(
                name: "created directory",
                path: "/root/Work",
                flags: flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemCreated),
                expected: [FolderEvent(path: "Work", kind: .directory)]
            ),
            MappingCase(
                name: "renamed directory",
                path: "/root/Work",
                flags: flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemRenamed),
                expected: [FolderEvent(path: "Work", kind: .directory)]
            ),
            MappingCase(
                name: "directory metadata change",
                path: "/root/Work",
                flags: flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemInodeMetaMod),
                expected: []
            ),
            MappingCase(
                name: "both file and directory",
                path: "/root/Work",
                flags: flags(
                    kFSEventStreamEventFlagItemIsFile,
                    kFSEventStreamEventFlagItemIsDir,
                    kFSEventStreamEventFlagItemRenamed
                ),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
            MappingCase(
                name: "must scan subdirectories",
                path: "/root/Work",
                flags: flags(kFSEventStreamEventFlagMustScanSubDirs),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
            MappingCase(
                name: "dropped by the kernel",
                path: "/root",
                flags: flags(kFSEventStreamEventFlagKernelDropped),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
            MappingCase(
                name: "dropped by the user space",
                path: "/root",
                flags: flags(kFSEventStreamEventFlagUserDropped),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
            MappingCase(
                name: "root changed",
                path: "/root",
                flags: flags(kFSEventStreamEventFlagRootChanged),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
            MappingCase(
                name: "path outside the root",
                path: "/elsewhere/a.md",
                flags: flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemCreated),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
            MappingCase(
                name: "sibling sharing the root's name as a prefix",
                path: "/rootless/a.md",
                flags: flags(kFSEventStreamEventFlagItemIsFile, kFSEventStreamEventFlagItemCreated),
                expected: [FolderEvent(path: "", kind: .rescanRequired)]
            ),
        ]

        @Test func dropsStructureEventsOfAnExistingRootItself() {
            let flags = Self.flags(kFSEventStreamEventFlagItemIsDir, kFSEventStreamEventFlagItemCreated)
            #expect(FolderWatcher.events(paths: ["/root"], flags: [flags], rootPath: "/root", rootExisted: true) == [])
            #expect(
                FolderWatcher.events(paths: ["/root"], flags: [flags], rootPath: "/root", rootExisted: false)
                    == [FolderEvent(path: "", kind: .directory)]
            )
        }

        @Test(arguments: mappingCases)
        func mapsFlagsToEvents(_ example: MappingCase) {
            let events = FolderWatcher.events(paths: [example.path], flags: [example.flags], rootPath: "/root")
            #expect(events == example.expected)
        }

        // MARK: Real file system events

        @Test func reportsACreatedNote() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try Self.write("one", to: root.appending(component: "a.md"))

                #expect(await recorder.wait { recorder.reportedPaths.contains(try! Self.path("a.md")) })
            }
        }

        @Test func reportsAModifiedNote() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(component: "a.md")
                try Self.write("one", to: file)
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try Self.write("two", to: file)

                #expect(await recorder.wait { recorder.reportedPaths.contains(try! Self.path("a.md")) })
            }
        }

        @Test func reportsADeletedNote() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(component: "a.md")
                try Self.write("one", to: file)
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try FileManager.default.removeItem(at: file)

                #expect(await recorder.wait { recorder.reportedPaths.contains(try! Self.path("a.md")) })
            }
        }

        @Test func reportsBothPathsOfARenamedNote() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(component: "a.md")
                try Self.write("one", to: file)
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try FileManager.default.moveItem(at: file, to: root.appending(component: "b.md"))

                let expected: Set<NotePath> = try [Self.path("a.md"), Self.path("b.md")]
                #expect(await recorder.wait { recorder.reportedPaths.isSuperset(of: expected) })
            }
        }

        @Test func reportsACreatedFolderAsEverything() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try FileManager.default.createDirectory(
                    at: root.appending(component: "Work"),
                    withIntermediateDirectories: false
                )

                #expect(await recorder.wait { recorder.reportedEverything })
            }
        }

        @Test func reportsARenamedFolderAsEverything() async throws {
            try await withTemporaryRoot { root in
                let folder = root.appending(component: "Work")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                try Self.write("one", to: folder.appending(component: "a.md"))
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try FileManager.default.moveItem(at: folder, to: root.appending(component: "Play"))

                #expect(await recorder.wait { recorder.reportedEverything })
            }
        }

        @Test func ignoresTemporaryFilesAndTheTrash() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try Self.write("one", to: root.appending(component: ".eminor-abc123.tmp"))
                try writeNoteFile(".trash/x.md", Data("one".utf8), in: root)
                try Self.write("one", to: root.appending(component: "notes.txt"))
                try Self.write("one", to: root.appending(component: "marker.md"))

                #expect(await recorder.wait { recorder.reportedPaths.contains(try! Self.path("marker.md")) })
                #expect(recorder.reportedPaths == [try Self.path("marker.md")])
                #expect(!recorder.reportedEverything)
            }
        }

        @Test func reportsEventsForARootGivenThroughASymbolicLink() async throws {
            try await withTemporaryRoot { root in
                let unresolved = URL(
                    filePath: root.path.hasPrefix("/private/")
                        ? String(root.path.dropFirst("/private".count)) : root.path
                )
                let watcher = FolderWatcher(root: unresolved)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try Self.write("one", to: root.appending(component: "a.md"))

                #expect(await recorder.wait { recorder.reportedPaths.contains(try! Self.path("a.md")) })
            }
        }

        @Test(.enabled(if: !isTemporaryVolumeCaseSensitive))
        func reportsEventsForARootSpelledInAnotherCase() async throws {
            try await withTemporaryRoot { root in
                let respelled = root.deletingLastPathComponent()
                    .appending(component: root.lastPathComponent.uppercased())
                let watcher = FolderWatcher(root: respelled)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try Self.write("one", to: root.appending(component: "a.md"))

                #expect(await recorder.wait { recorder.reportedPaths.contains(try! Self.path("a.md")) })
            }
        }

        // MARK: Delivery and lifecycle

        @Test func mergesChangesMadeWhileTheConsumerIsNotReading() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())

                try Self.write("one", to: root.appending(component: "a.md"))
                try Self.write("two", to: root.appending(component: "b.md"))
                let expected: Set<NotePath> = try [Self.path("a.md"), Self.path("b.md")]
                let merged = await Self.wait {
                    if case .notes(let paths, _) = watcher.pendingChange { return paths.isSuperset(of: expected) }
                    return false
                }
                #expect(merged)

                var iterator = stream.makeAsyncIterator()
                let first = await iterator.next()
                guard case .notes(let paths, _) = first else {
                    Issue.record("expected a notes change, got \(String(describing: first))")
                    return
                }
                #expect(paths.isSuperset(of: expected))
            }
        }

        @Test func endingTheStreamReleasesTheEventStream() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                var stream = watcher.changes()
                #expect(stream != nil)
                #expect(watcher.liveStreamCount == 1)

                stream = nil
                #expect(
                    await Self.wait {
                        watcher.waitForStop(); return watcher.liveStreamCount == 0
                    }
                )
            }
        }

        @Test func cancellingTheConsumerReleasesTheEventStream() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                #expect(watcher.liveStreamCount == 1)

                recorder.stop()
                #expect(
                    await Self.wait {
                        watcher.waitForStop(); return watcher.liveStreamCount == 0
                    }
                )
            }
        }

        @Test func aSecondCallReturnsNoStream() async throws {
            try await withTemporaryRoot { root in
                let watcher = FolderWatcher(root: root)
                let stream = watcher.changes()
                #expect(stream != nil)
                #expect(watcher.changes() == nil)
                #expect(watcher.liveStreamCount == 1)
            }
        }

        @Test func watchesAMissingRootUntilItIsCreated() async throws {
            try await withTemporaryRoot { parent in
                let root = parent.appending(component: "notes")
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)

                #expect(await recorder.wait { recorder.reportedEverything })
            }
        }

        @Test func reportsARootRemovedAndCreatedAgainAsEverything() async throws {
            try await withTemporaryRoot { parent in
                let root = parent.appending(component: "notes")
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
                try Self.write("one", to: root.appending(component: "a.md"))
                let watcher = FolderWatcher(root: root)
                let stream = try #require(watcher.changes())
                let recorder = Recorder.start(stream)
                defer { recorder.stop() }

                try FileManager.default.removeItem(at: root)
                #expect(await recorder.wait { recorder.reportedEverything })
                let removalChanges = recorder.changes.count

                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
                try Self.write("two", to: root.appending(component: "b.md"))

                #expect(await recorder.wait { recorder.changes.count > removalChanges })
            }
        }
    }
#endif
