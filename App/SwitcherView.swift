import AppKit
import EMinorAppCore
import EMinorCore
import SwiftUI

struct SwitcherView: View {
    let model: SwitcherModel
    let hidesScrollBars: Bool

    var body: some View {
        if model.isPresented {
            VStack(spacing: 0) {
                if let message = model.message {
                    SwitcherErrorCaption(text: message.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    Divider()
                }
                results
                Divider()
                SwitcherHintBar(hints: model.hints)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    @ViewBuilder private var results: some View {
        if model.results.isEmpty {
            Text(emptyText)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    private var emptyText: String {
        if !model.query.isEmpty {
            return String(localized: "No matching notes")
        }
        return model.isConflictsOnly ? String(localized: "No conflict notes") : String(localized: "No notes")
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
                .padding(.horizontal, 8)
            }
            .scrollIndicators(hidesScrollBars ? .never : .automatic)
            // Pinning moves the selected row without changing its path, so both triggers are needed
            .onChange(of: model.selectedPath) { scrollToSelection(proxy) }
            .onChange(of: model.selectedIndex) { scrollToSelection(proxy) }
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        if let path = model.selectedPath {
            proxy.scrollTo(path)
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
