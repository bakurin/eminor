#if canImport(Darwin)
    import Darwin
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCoreApple

    struct DatalessContentAvailabilityTests {
        private let availability = DatalessContentAvailability()

        @Test func ordinaryFileIsLocal() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(path: "note.md")
                try Data("text".utf8).write(to: file)
                #expect(availability.isContentLocal(at: file))
            }
        }

        @Test func missingFileIsLocal() async throws {
            try await withTemporaryRoot { root in
                #expect(availability.isContentLocal(at: root.appending(path: "missing.md")))
            }
        }

        @Test func datalessFlagMarksContentAsRemoved() {
            #expect(DatalessContentAvailability.isDataless(flags: UInt32(SF_DATALESS)))
            #expect(DatalessContentAvailability.isDataless(flags: UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)))
        }

        @Test func otherFlagsDoNotMarkContentAsRemoved() {
            #expect(!DatalessContentAvailability.isDataless(flags: 0))
            #expect(!DatalessContentAvailability.isDataless(flags: UInt32(UF_HIDDEN) | UInt32(UF_IMMUTABLE)))
        }

        @Test func downloadRequestOutsideICloudIsRefused() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(path: "note.md")
                try Data("text".utf8).write(to: file)
                #expect(!availability.requestDownload(at: file))
            }
        }
    }
#endif
