import Observation

// AppKit makes the hosting view first responder; only SwiftUI can then move focus into the search field
@MainActor
@Observable
final class SwitcherFocus {
    private(set) var request = 0

    func requestSearchField() {
        request += 1
    }
}
