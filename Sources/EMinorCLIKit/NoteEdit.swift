import EMinorCore

// Loads one note, changes it and saves it; the commands that edit an existing note share this
enum NoteEdit {
    // A change that leaves the file's bytes as they were writes nothing. With `--json` the note object is printed
    static func apply(
        to ref: String,
        in root: NotesRoot,
        context: CLIContext,
        output: Output,
        change: (inout NoteDocument) throws(NoteEditError) -> Void
    ) async throws(CLIError) -> LoadedNote {
        let store = try await root.openStore(context: context)
        var note = try await NoteRef.load(ref, in: store)
        do throws(NoteEditError) {
            try change(&note.document)
        } catch {
            throw CLIError(error, path: note.path)
        }
        let saved: LoadedNote
        do throws(StoreError) {
            saved = try await store.save(note)
        } catch {
            throw CLIError(error)
        }
        if output.isJSON {
            output.writeJSON(try await NoteJSON.describing(saved.path, in: store).jsonValue)
        }
        return saved
    }
}
