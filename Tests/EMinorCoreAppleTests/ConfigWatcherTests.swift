#if canImport(Darwin)
    import Darwin
    import Dispatch
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCoreApple

    struct ConfigWatcherTests {
        enum Layout: CaseIterable, CustomTestStringConvertible {
            case onlyHome
            case configWithoutDirectory
            case directoryWithoutFile
            case regularFile
            case linkToFile
            case danglingLink
            case directoryLink

            var testDescription: String { String(describing: self) }
        }

        private static var directoryEvents: DispatchSource.FileSystemEvent { [.write, .delete, .rename] }
        private static var fileEvents: DispatchSource.FileSystemEvent {
            [.write, .extend, .attrib, .delete, .rename, .link]
        }

        private static func watched(_ url: URL, _ events: DispatchSource.FileSystemEvent) -> ConfigWatcher.WatchedPath {
            ConfigWatcher.WatchedPath(path: url.path, events: events)
        }

        private static func write(_ text: String, to url: URL) throws {
            try Data(text.utf8).write(to: url)
        }

        private static func awaitEvent(of watcher: ConfigWatcher, after count: Int) async -> Bool {
            let deadline = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < deadline {
                if watcher.eventCount > count { return true }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return false
        }

        @Test(arguments: Layout.allCases)
        func watchSetFollowsTheLayout(layout: Layout) async throws {
            try await withTemporaryRoot { home in
                let fileManager = FileManager.default
                let configParent = home.appending(component: ".config")
                let directory = configParent.appending(component: "eminor")
                let file = directory.appending(component: "config.json")
                let elsewhere = home.appending(component: "dotfiles")
                var expected: [ConfigWatcher.WatchedPath]

                switch layout {
                case .onlyHome:
                    expected = [Self.watched(home, Self.directoryEvents)]
                case .configWithoutDirectory:
                    try fileManager.createDirectory(at: configParent, withIntermediateDirectories: true)
                    expected = [Self.watched(configParent, Self.directoryEvents)]
                case .directoryWithoutFile:
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                    expected = [Self.watched(directory, Self.directoryEvents)]
                case .regularFile:
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                    try Self.write("{}", to: file)
                    expected = [Self.watched(directory, Self.directoryEvents), Self.watched(file, Self.fileEvents)]
                case .linkToFile:
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                    try fileManager.createDirectory(at: elsewhere, withIntermediateDirectories: true)
                    try Self.write("{}", to: elsewhere.appending(component: "config.json"))
                    try fileManager.createSymbolicLink(
                        at: file,
                        withDestinationURL: elsewhere.appending(component: "config.json")
                    )
                    expected = [
                        Self.watched(directory, Self.directoryEvents),
                        Self.watched(file, Self.fileEvents),
                        Self.watched(elsewhere, Self.directoryEvents),
                    ]
                case .danglingLink:
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                    try fileManager.createDirectory(at: elsewhere, withIntermediateDirectories: true)
                    try fileManager.createSymbolicLink(
                        at: file,
                        withDestinationURL: elsewhere.appending(component: "missing.json")
                    )
                    expected = [
                        Self.watched(directory, Self.directoryEvents),
                        Self.watched(elsewhere, Self.directoryEvents),
                    ]
                case .directoryLink:
                    try fileManager.createDirectory(at: configParent, withIntermediateDirectories: true)
                    try fileManager.createDirectory(at: elsewhere, withIntermediateDirectories: true)
                    try Self.write("{}", to: elsewhere.appending(component: "config.json"))
                    try fileManager.createSymbolicLink(at: directory, withDestinationURL: elsewhere)
                    expected = [
                        Self.watched(directory, Self.directoryEvents),
                        Self.watched(configParent, Self.directoryEvents),
                        Self.watched(file, Self.fileEvents),
                    ]
                }

                let actual = ConfigWatcher.watchSet(fileURL: file, homeDirectory: home)
                #expect(Set(actual.map(\.path)) == Set(expected.map(\.path)))
                for item in expected {
                    #expect(actual.first { $0.path == item.path }?.events == item.events)
                }
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func watchSetSkipsAnUnopenableDirectory() async throws {
            try await withTemporaryRoot { home in
                let fileManager = FileManager.default
                let configParent = home.appending(component: ".config")
                let directory = configParent.appending(component: "eminor")
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                try fileManager.setAttributes([.posixPermissions: 0o000], ofItemAtPath: directory.path)
                defer {
                    try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
                }

                let actual = ConfigWatcher.watchSet(
                    fileURL: directory.appending(component: "config.json"),
                    homeDirectory: home
                )
                #expect(actual == [Self.watched(configParent, Self.directoryEvents)])
            }
        }

        @Test
        func aSecondCallEndsTheFirstStreamAndKeepsOneWatchSet() async throws {
            try await withTemporaryRoot { home in
                let directory = home.appending(component: ".config/eminor")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(component: "config.json")
                try Self.write("{}", to: file)
                let watcher = ConfigWatcher(fileURL: file, homeDirectory: home)

                let first = watcher.changes()
                let second = watcher.changes()
                var iterator = first.makeAsyncIterator()
                #expect(await iterator.next() == nil)
                watcher.waitForCancellation()
                #expect(watcher.openDescriptorCount == 2)
                withExtendedLifetime(second) {}
            }
        }

        @Test
        func terminatingTheStreamClosesEveryDescriptor() async throws {
            try await withTemporaryRoot { home in
                let directory = home.appending(component: ".config/eminor")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(component: "config.json")
                try Self.write("{}", to: file)
                let watcher = ConfigWatcher(fileURL: file, homeDirectory: home)

                let stream = watcher.changes()
                let consumer = Task {
                    for await _ in stream {}
                }
                #expect(watcher.openDescriptorCount == 2)
                consumer.cancel()
                await consumer.value
                watcher.waitForCancellation()
                #expect(watcher.openDescriptorCount == 0)
            }
        }

        @Test
        func atomicReplaceOfTheFileIsReported() async throws {
            try await withTemporaryRoot { home in
                let directory = home.appending(component: ".config/eminor")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(component: "config.json")
                try Self.write("{}", to: file)
                let watcher = ConfigWatcher(fileURL: file, homeDirectory: home)
                let stream = watcher.changes()

                let before = watcher.eventCount
                try Data("{\"version\": 1}".utf8).write(to: file, options: .atomic)
                #expect(await Self.awaitEvent(of: watcher, after: before))
                withExtendedLifetime(stream) {}
            }
        }

        @Test
        func inPlaceAppendIsReported() async throws {
            try await withTemporaryRoot { home in
                let directory = home.appending(component: ".config/eminor")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(component: "config.json")
                try Self.write("{}", to: file)
                let watcher = ConfigWatcher(fileURL: file, homeDirectory: home)
                let stream = watcher.changes()

                let before = watcher.eventCount
                let handle = try FileHandle(forWritingTo: file)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data("\n".utf8))
                try handle.close()
                #expect(await Self.awaitEvent(of: watcher, after: before))
                withExtendedLifetime(stream) {}
            }
        }

        @Test
        func deletingAndRecreatingTheDirectoryIsReported() async throws {
            try await withTemporaryRoot { home in
                let fileManager = FileManager.default
                let directory = home.appending(component: ".config/eminor")
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(component: "config.json")
                try Self.write("{}", to: file)
                let watcher = ConfigWatcher(fileURL: file, homeDirectory: home)
                let stream = watcher.changes()

                try fileManager.removeItem(at: directory)
                #expect(await Self.awaitEvent(of: watcher, after: 0))

                let before = watcher.eventCount
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                #expect(await Self.awaitEvent(of: watcher, after: before))

                let beforeFile = watcher.eventCount
                try Self.write("{}", to: file)
                #expect(await Self.awaitEvent(of: watcher, after: beforeFile))
                withExtendedLifetime(stream) {}
            }
        }

        @Test
        func atomicReplaceOfALinkTargetIsReported() async throws {
            try await withTemporaryRoot { home in
                let fileManager = FileManager.default
                let directory = home.appending(component: ".config/eminor")
                let elsewhere = home.appending(component: "dotfiles")
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                try fileManager.createDirectory(at: elsewhere, withIntermediateDirectories: true)
                let target = elsewhere.appending(component: "config.json")
                try Self.write("{}", to: target)
                let file = directory.appending(component: "config.json")
                try fileManager.createSymbolicLink(at: file, withDestinationURL: target)
                let watcher = ConfigWatcher(fileURL: file, homeDirectory: home)
                let stream = watcher.changes()

                let before = watcher.eventCount
                try Data("{\"version\": 1}".utf8).write(to: target, options: .atomic)
                #expect(await Self.awaitEvent(of: watcher, after: before))
                withExtendedLifetime(stream) {}
            }
        }
    }
#endif
