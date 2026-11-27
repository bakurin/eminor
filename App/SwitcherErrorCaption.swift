import SwiftUI

struct SwitcherErrorCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.red)
    }
}
