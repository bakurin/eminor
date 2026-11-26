#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct LastNoteReferenceTests {
        private static let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"

        @Test(arguments: ["id:" + id, "path:folder/note.md", "path:a.md"])
        func aStoredValueRoundTrips(stored: String) throws {
            let reference = try #require(LastNoteReference(storedValue: stored))

            #expect(reference.storedValue == stored)
        }

        @Test(arguments: [
            "", "id:", "id:not-a-uuid", "path:", "path:../escape.md", "path:note.txt", "other:a.md", "a.md",
        ])
        func anInvalidStoredValueIsRejected(stored: String) {
            #expect(LastNoteReference(storedValue: stored) == nil)
        }
    }
#endif
