/// The successful outcome of a ``ControlCommand``.
public enum ControlResult: Equatable, Sendable {
    /// The app's version string.
    case ping(app: String)
    case panel(isVisible: Bool)
    /// The opened note; `id` is `nil` for a note without a frontmatter `id`.
    case noteOpened(id: NoteID?, path: NotePath)

    /// The `result` object of the protocol's success reply.
    public var json: JSONValue {
        switch self {
        case .ping(let app):
            .object(["app": .string(app), "protocol": .integer(Int64(ControlProtocol.version))])
        case .panel(let isVisible):
            .object(["visible": .bool(isVisible)])
        case .noteOpened(let id, let path):
            .object([
                "id": id.map { .string($0.description) } ?? .null,
                "path": .string(path.description),
            ])
        }
    }
}
