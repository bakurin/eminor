import EMinorCore

// Tags given on the command line, checked before a command touches any note
enum TagArgument {
    static func parse(_ names: [String]) throws(CLIError) -> [Tag] {
        var tags: [Tag] = []
        for name in names {
            do {
                tags.append(try Tag(name))
            } catch {
                throw CLIError(error, tag: name)
            }
        }
        return tags
    }
}
