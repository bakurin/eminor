import EMinorCLIKit
import Testing

#if os(macOS) || os(iOS)
    import EMinorCoreApple
#endif

struct CLIContextTests {
    #if os(macOS) || os(iOS)
        @Test func liveContextCoordinatesFileAccess() {
            #expect(CLIContext.live().fileAccess is CoordinatedFileAccess)
        }
    #endif
}
