import AppKit
import EMinorAppCore
import EMinorCore
import SwiftUI

struct SwitcherView: View {
    let model: SwitcherModel
    let focus: SwitcherFocus
    let hidesScrollBars: Bool
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        if model.isPresented {
            VStack(spacing: 0) {
                searchField
                if let message = model.message {
                    SwitcherErrorCaption(text: message.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
                Divider()
                results
                if let title = model.createTitle, !model.results.isEmpty {
                    Divider()
                    createHint(title: title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .onChange(of: focus.request, initial: true) { isSearchFocused = true }
            .onChange(of: model.tagField == nil) { _, isClosed in
                if isClosed {
                    isSearchFocused = true
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(
                String(localized: "Search notes"),
                text: Binding(get: { model.query }, set: { model.setQuery($0) })
            )
            .textFieldStyle(.plain)
            .focused($isSearchFocused)
            .accessibilityLabel(String(localized: "Search notes"))
        }
        .font(.title3)
        .padding(12)
    }

    @ViewBuilder private var results: some View {
        if model.results.isEmpty {
            Group {
                if let title = model.createTitle {
                    createHint(title: title)
                } else {
                    Text("No notes")
                }
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    private func createHint(title: String) -> Text {
        Text("⌘↵ Create “\(title)”")
    }

    private var list: some View {
        let now = Date.now
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.results, id: \.path) { summary in
                        SwitcherRow(
                            summary: summary,
                            isSelected: summary.path == model.selectedPath,
                            now: now,
                            tagField: model.tagField?.path == summary.path ? model.tagField : nil,
                            setTagText: { model.setTagText($0) }
                        )
                        .id(summary.path)
                        .onTapGesture {
                            guard model.tagField == nil else { return }
                            model.select(summary.path)
                            open()
                        }
                    }
                }
            }
            .scrollIndicators(hidesScrollBars ? .never : .automatic)
            .onChange(of: model.selectedPath) { _, path in
                if let path {
                    proxy.scrollTo(path)
                }
            }
        }
    }

    private func open() {
        Task {
            if !(await model.openSelected()) {
                NSSound.beep()
            }
        }
    }
}
