import EMinorCLIKit
import Foundation

exit(await CLI.run(arguments: Array(CommandLine.arguments.dropFirst()), context: CLIContext.live()))
