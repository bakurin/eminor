#if DEBUG
    import AppKit
    import os

    // Compares every change of the text storage with the edit announced in `shouldChangeText`. Only lengths and
    // ranges are kept, never text
    @MainActor
    final class StorageEditCheck {
        private struct Announcement {
            let range: NSRange
            let replacementLength: Int

            var changeInLength: Int { replacementLength - range.length }
        }

        private let logger = Logger(subsystem: "app.eminor.EMinor", category: "editor")
        private var announcements: [Announcement] = []
        private(set) var processedEdits = 0

        func announce(range: NSRange, replacementLength: Int) {
            announcements.append(Announcement(range: range, replacementLength: replacementLength))
        }

        func clearAnnouncements() {
            announcements.removeAll()
        }

        // `isExpectedWithoutAnnouncement` covers the changes that do not pass through `shouldChangeText`: undo, redo,
        // composition and the app's own replacement of the whole text
        func processed(
            editedRange: NSRange,
            changeInLength: Int,
            isExpectedWithoutAnnouncement: Bool,
            modelGeneration: Int
        ) {
            processedEdits += 1
            assert(
                modelGeneration == processedEdits,
                "The model is at generation \(modelGeneration) after \(processedEdits) edits of the text"
            )
            if let index = announcements.firstIndex(where: {
                $0.changeInLength == changeInLength && $0.range.location == editedRange.location
            }) {
                announcements.removeSubrange(...index)
                return
            }
            guard !isExpectedWithoutAnnouncement else {
                return
            }
            logger.error(
                "Text changed without shouldChangeText: edited \(NSStringFromRange(editedRange), privacy: .private), length change \(changeInLength)"
            )
        }

        func recordSynchronousParse(causedByEdit: Bool) {
            guard causedByEdit else {
                return
            }
            logger.error("Synchronous parse caused by an edit")
        }
    }
#endif
