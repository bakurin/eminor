import AppKit
import EMinorAppCore
import EMinorCore
import UniformTypeIdentifiers

// Runs the Export save sheets on the panel and writes what the user confirmed
@MainActor
final class NoteExportCoordinator: NSObject, NSOpenSavePanelDelegate {
    private typealias Write = @MainActor (URL) async throws(NoteExportError) -> Void

    private nonisolated static let errorDomain = "app.eminor.EMinor.export"
    private nonisolated static let insideNotesFolderCode = 1

    private let window: NSWindow
    private let exporter: NoteExporter
    private let notesRoot: () -> URL?

    init(window: NSWindow, exporter: NoteExporter, notesRoot: @escaping () -> URL?) {
        self.window = window
        self.exporter = exporter
        self.notesRoot = notesRoot
    }

    // `notePath` names the note's file, when it has one
    func exportMarkdown(text: String, notePath: NotePath?) {
        let name = suggestedFileName(notePath: notePath, text: text, fileExtension: "md")
        let data = Data(text.utf8)
        presentSaveSheet(name: name, type: UTType(filenameExtension: "md") ?? .plainText) {
            [exporter, notesRoot] (url) async throws(NoteExportError) in
            try await exporter.write(data, to: url, notesRoot: notesRoot())
        }
    }

    func exportPDF(text: String, notePath: NotePath?, theme: PreviewTheme) {
        let name = suggestedFileName(notePath: notePath, text: text, fileExtension: "pdf")
        presentSaveSheet(name: name, type: .pdf) { [exporter, notesRoot] (url) async throws(NoteExportError) in
            let document = await exporter.render(text)
            let temporaryURL = FileManager.default.temporaryDirectory
                .appending(path: "eminor-export-\(UUID().uuidString).pdf", directoryHint: .notDirectory)
            guard NotePDFExporter.printPDF(document, theme: theme, to: temporaryURL) else {
                // The failed print may have left a partial file
                try? FileManager.default.removeItem(at: temporaryURL)
                throw .failed
            }
            try await exporter.moveFile(at: temporaryURL, to: url, notesRoot: notesRoot())
        }
    }

    // NSOpenSavePanelDelegate is not main actor isolated, yet a sheet only calls it on the main thread
    nonisolated func panel(_ sender: Any, validate url: URL) throws {
        let isInside = MainActor.assumeIsolated {
            notesRoot().map { NoteExport.isInsideNotesFolder(url, notesRoot: $0) } ?? false
        }
        if isInside {
            throw NSError(
                domain: Self.errorDomain,
                code: Self.insideNotesFolderCode,
                userInfo: [NSLocalizedDescriptionKey: NoteExportError.insideNotesFolder.text]
            )
        }
    }

    private func suggestedFileName(notePath: NotePath?, text: String, fileExtension: String) -> String {
        NoteExport.suggestedFileName(
            notePath: notePath,
            text: text,
            fileExtension: fileExtension,
            createdAt: .now,
            timeZone: .current
        )
    }

    private func presentSaveSheet(name: String, type: UTType, write: @escaping Write) {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [type]
        savePanel.nameFieldStringValue = name
        savePanel.canCreateDirectories = true
        savePanel.delegate = self
        savePanel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = savePanel.url else {
                return
            }
            MainActor.assumeIsolated {
                self?.confirm(url: url, write: write)
            }
        }
        // The remembered folder is unknown until the sheet is presented
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        if let documents,
            let folder = NoteExport.startingFolder(
                remembered: savePanel.directoryURL,
                notesRoot: notesRoot(),
                documents: documents
            )
        {
            savePanel.directoryURL = folder
        }
    }

    private func confirm(url: URL, write: @escaping Write) {
        Task { [weak self] in
            do throws(NoteExportError) {
                try await write(url)
            } catch {
                self?.showFailure(error)
            }
        }
    }

    // A write confirmed before the panel hid finishes; its failure is not worth bringing the panel back for
    private func showFailure(_ error: NoteExportError) {
        guard window.isVisible else {
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "The note was not exported")
        alert.informativeText = error.text
        alert.addButton(withTitle: String(localized: "OK"))
        alert.beginSheetModal(for: window)
    }
}
