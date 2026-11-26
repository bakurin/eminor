/// The outcome of ``EditorSession/setNotesFolder(_:folderKey:)``.
public enum FolderSwitch: Sendable, Equatable {
    case switched
    case refused
    case unusable
}
