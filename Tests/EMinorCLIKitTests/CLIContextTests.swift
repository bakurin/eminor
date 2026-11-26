import EMinorCLIKit
import Testing

#if os(macOS) || os(iOS)
    import EMinorCoreApple
#endif

struct CLIContextTests {
    @Test func liveContextUsesTheSpecifiedControlTimeouts() {
        let timeouts = CLIContext.live().controlTimeouts

        #expect(timeouts.reply == .seconds(10))
        #expect(timeouts.ping == .seconds(1))
    }

    #if os(macOS) || os(iOS)
        @Test func liveContextCoordinatesFileAccess() {
            #expect(CLIContext.live().fileAccess is CoordinatedFileAccess)
        }
    #endif
}
