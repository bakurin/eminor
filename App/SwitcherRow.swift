import EMinorAppCore
import EMinorCore
import SwiftUI

struct SwitcherRow: View {
    let summary: NoteSummary
    let isSelected: Bool
    let now: Date
    let tagField: TagField?
    let setTagText: (String) -> Void
    @FocusState private var isTagFieldFocused: Bool
    @Environment(\.appearsActive) private var appearsActive

    private static let selectedSecondaryOpacity = 0.75
    private static let selectedBadgeOpacity = 0.55
    private static let badgeOpacity = 0.25
    private static let selectionCornerRadius: CGFloat = 8

    private var usesEmphasizedSelection: Bool { isSelected && appearsActive }
    private var primaryColor: Color {
        usesEmphasizedSelection ? Color(nsColor: .alternateSelectedControlTextColor) : .primary
    }
    private var secondaryColor: Color {
        usesEmphasizedSelection
            ? Color(nsColor: .alternateSelectedControlTextColor).opacity(Self.selectedSecondaryOpacity) : .secondary
    }
    private var selectionColor: Color {
        appearsActive
            ? Color(nsColor: .selectedContentBackgroundColor)
            : Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: summary.isPinned ? "pin.fill" : "doc.text")
                .foregroundStyle(secondaryColor)
                .accessibilityLabel(String(localized: "Pinned"))
                .accessibilityHidden(!summary.isPinned)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(summary.title)
                        .foregroundStyle(primaryColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if summary.isConflictNote {
                        Text("Conflict")
                            .font(.caption2)
                            .foregroundStyle(primaryColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                .orange.opacity(
                                    usesEmphasizedSelection ? Self.selectedBadgeOpacity : Self.badgeOpacity
                                ),
                                in: Capsule()
                            )
                            .accessibilityLabel(String(localized: "Conflict note"))
                    }
                }
                if let tagField {
                    tagEditor(tagField)
                } else if !summary.path.folder.isEmpty || !summary.tags.isEmpty {
                    HStack(spacing: 6) {
                        if !summary.path.folder.isEmpty {
                            Text(summary.path.folder)
                        }
                        if !summary.tags.isEmpty {
                            Text(summary.tags.map { "#\($0.name)" }.joined(separator: " "))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(Self.relativeTime(of: summary.updated, now: now))
                .font(.caption)
                .foregroundStyle(secondaryColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: Self.selectionCornerRadius, style: .continuous).fill(selectionColor)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func tagEditor(_ field: TagField) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(
                String(localized: "Tags, separated by spaces"),
                text: Binding(get: { field.text }, set: { setTagText($0) })
            )
            .textFieldStyle(.roundedBorder)
            .focused($isTagFieldFocused)
            .onAppear { isTagFieldFocused = true }
            .accessibilityLabel(String(localized: "Tags"))
            if !field.invalidNames.isEmpty {
                SwitcherErrorCaption(
                    text: String(localized: "Not valid tags: \(field.invalidNames.joined(separator: ", "))")
                )
            } else if let failure = field.failure {
                SwitcherErrorCaption(text: failure.text)
            }
        }
    }

    // The view's body runs on the main actor, which is the formatter's only user
    @MainActor private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    @MainActor private static func relativeTime(of date: Date, now: Date) -> String {
        relativeFormatter.localizedString(for: date, relativeTo: now)
    }
}
