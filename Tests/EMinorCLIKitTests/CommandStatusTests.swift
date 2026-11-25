import Testing

@testable import EMinorCLIKit

struct CommandStatusTests {
    @Test(arguments: [(CommandStatus.success, Int32(0)), (CommandStatus.failure, Int32(1))])
    func mapsToTheSpecExitCode(status: CommandStatus, exitCode: Int32) {
        #expect(status.exitCode == exitCode)
    }
}
