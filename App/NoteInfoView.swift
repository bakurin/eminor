import EMinorAppCore
import EMinorCore
import SwiftUI

struct NoteInfoView: View {
    let model: NoteInfoModel
    let revealNote: @MainActor (NotePath) -> Void

    var body: some View {
        if model.isPresented, let content = model.content {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch content {
                    case .notSaved:
                        status(String(localized: "Not saved yet"))
                    case .deletedElsewhere:
                        status(String(localized: "Deleted elsewhere; the text is kept in the editor"))
                    case .unavailable(let title):
                        heading(title)
                        status(String(localized: "Details unavailable"))
                    case .note(let summary, let statuses):
                        heading(summary.title)
                        ForEach(Array(statuses.enumerated()), id: \.offset) { status($0.element.text) }
                        rows(for: summary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.title2.bold())
            .textSelection(.enabled)
            .accessibilityAddTraits(.isHeader)
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
    }

    private func rows(for summary: NoteSummary) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
            row(String(localized: "Folder")) {
                Text(summary.path.folder.isEmpty ? String(localized: "Notes folder") : summary.path.folder)
            }
            row(String(localized: "File")) {
                HStack {
                    Text(summary.path.filename)
                    Button(String(localized: "Show in Finder")) {
                        revealNote(summary.path)
                    }
                }
            }
            row(String(localized: "Created")) {
                Text(Self.dateText(summary.created))
            }
            row(String(localized: "Updated")) {
                Text("\(Self.dateText(summary.updated)) (\(Self.relativeText(summary.updated)))")
            }
            row(String(localized: "Tags")) {
                Text(
                    summary.tags.isEmpty
                        ? String(localized: "None") : summary.tags.map { "#\($0.name)" }.joined(separator: " ")
                )
            }
            row(String(localized: "Pinned")) {
                Text(summary.isPinned ? String(localized: "Yes") : String(localized: "No"))
            }
            row(String(localized: "ID")) {
                Text(summary.id?.shortID ?? String(localized: "None"))
            }
        }
    }

    private func row<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            value()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func dateText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private static func relativeText(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }
}
