import ArgumentParser
import Testing

@testable import EMinorCLIKit

struct GlobalOptionsTests {
    private struct ProbeCommand: EMinorCommand {
        @OptionGroup var global: GlobalOptions

        func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
            .success
        }
    }

    @Test func defaultsToTextOutputAndNoDirectory() throws {
        let options = try GlobalOptions.parse([])

        #expect(options.directory == nil)
        #expect(!options.isJSON)
    }

    @Test func parsesDirAndJSON() throws {
        let options = try GlobalOptions.parse(["--dir", "~/Notes", "--json"])

        #expect(options.directory == "~/Notes")
        #expect(options.isJSON)
    }

    @Test func emptyDirIsParsedForTheRootToReject() throws {
        #expect(try GlobalOptions.parse(["--dir", ""]).directory == "")
    }

    @Test(arguments: [([], false), (["--json"], true), (["--dir", "/notes", "--json"], true)])
    func commandsTakeJSONOutputFromTheirGlobalOptions(arguments: [String], isJSON: Bool) throws {
        #expect(try ProbeCommand.parse(arguments).isJSONOutput == isJSON)
    }
}
