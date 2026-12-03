import EMinorAppCore
import SwiftUI

struct SwitcherHintBar: View {
    let hints: [SwitcherHint]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HintItem(hint: hint)
                    .layoutPriority(hint.isCreate ? -1 : 0)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hints.map(\.accessibilityText).joined(separator: ", "))
    }
}

private struct HintItem: View {
    let hint: SwitcherHint

    var body: some View {
        HStack(spacing: 6) {
            label
            HStack(spacing: 2) {
                ForEach(Array(hint.keys.enumerated()), id: \.offset) { _, key in
                    KeyCap(key: key)
                }
            }
            .fixedSize()
        }
    }

    // Only the create hint's title may shrink, so a long title is cut before any key
    @ViewBuilder private var label: some View {
        let text = Text(hint.label).lineLimit(1)
        if hint.isCreate {
            text.truncationMode(.tail)
        } else {
            text.fixedSize()
        }
    }
}

private struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 17)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

extension SwitcherHint {
    fileprivate var isCreate: Bool {
        if case .create = self {
            return true
        }
        return false
    }
}
