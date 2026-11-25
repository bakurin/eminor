// A `--folder` value as the store takes it
enum FolderArgument {
    // Shell completion ends a folder name with `/`, which a folder path does not otherwise allow
    static func normalized(_ folder: String) -> String {
        guard folder.hasSuffix("/"), folder.count > 1 else {
            return folder
        }
        return String(folder.dropLast())
    }
}
