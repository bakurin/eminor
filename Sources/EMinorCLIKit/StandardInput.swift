import Foundation

// Text a command reads with `--stdin`
enum StandardInput {
    static func text(in context: CLIContext) throws(CLIError) -> String {
        let data: Data
        do {
            data = try context.readStandardInput()
        } catch {
            throw CLIError(
                code: .ioError,
                message: "could not read standard input; check that the input is a readable file or pipe"
            )
        }
        guard let text = String(validating: data, as: UTF8.self) else {
            throw CLIError.usage("standard input is not valid UTF-8 text; convert it to UTF-8 and try again")
        }
        return text
    }
}
