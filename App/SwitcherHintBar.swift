import EMinorAppCore
import SwiftUI

struct SwitcherHintBar: View {
    let hints: [SwitcherHint]

    var body: some View {
        Text(hints.map(\.text).joined(separator: "   "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(hints.map(\.accessibilityText).joined(separator: ", "))
    }
}
