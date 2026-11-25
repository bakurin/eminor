import EMinorCore

struct TrashedNote: Equatable, Sendable {
    let path: NotePath
    // Relative to the notes root, as on disk: `.trash/work/a.md`
    let trashPath: String

    var jsonValue: JSONValue {
        .object([
            "path": .string(path.description),
            "trashPath": .string(trashPath),
        ])
    }
}
