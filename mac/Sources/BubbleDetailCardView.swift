import AppKit
import SwiftUI

// MARK: - Non-Activating Detail Card Floating Panel

final class BubbleDetailCardPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

// MARK: - Frosted Liquid Glass Backdrop

struct BubbleDetailCardBackdrop: NSViewRepresentable {
    var cornerRadius: CGFloat = 14.0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .popover
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.layer?.cornerRadius = cornerRadius
    }
}

// MARK: - View Model

@MainActor
final class BubbleDetailCardViewModel: ObservableObject {
    @Published var entry: Entry
    @Published var colorHex: String
    @Published var celestialSummary: String?

    var onClose: (() -> Void)?
    var onToggleComplete: (() -> Void)?
    var onEdit: (() -> Void)?
    var onUnpin: (() -> Void)?

    init(
        entry: Entry,
        colorHex: String,
        celestialSummary: String? = nil,
        onClose: (() -> Void)? = nil,
        onToggleComplete: (() -> Void)? = nil,
        onEdit: (() -> Void)? = nil,
        onUnpin: (() -> Void)? = nil
    ) {
        self.entry = entry
        self.colorHex = colorHex
        self.celestialSummary = celestialSummary
        self.onClose = onClose
        self.onToggleComplete = onToggleComplete
        self.onEdit = onEdit
        self.onUnpin = onUnpin
    }
}

// MARK: - Detail Card Content View

struct BubbleDetailCardView: View {
    @ObservedObject var viewModel: BubbleDetailCardViewModel

    static let cardWidth: CGFloat = 264.0

    private var entry: Entry { viewModel.entry }
    private var isHighPriority: Bool { entry.effectivePriority == .high }
    private var isClearGlass: Bool { BubbleColor.isClear(viewModel.colorHex) }

    private var trimmedSubject: String {
        entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNotes: String {
        entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var kindAndSubjectText: String {
        let kindTitle = entry.typeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedKind = kindTitle.isEmpty ? entry.kind.title : kindTitle
        return trimmedSubject.isEmpty ? resolvedKind : "\(resolvedKind) · \(trimmedSubject)"
    }

    private var dueInfo: (text: String, color: Color)? {
        guard let due = entry.startsOn else { return nil }
        let days = DateText.calendar.dateComponents(
            [.day],
            from: DateText.startOfDay(.now),
            to: DateText.startOfDay(due)
        ).day

        let baseLabel: String
        let color: Color
        if let days {
            switch days {
            case ..<(-1):
                baseLabel = "\(DateText.dueLabel(due)) (\(-days)d overdue)"
                color = .red
            case -1:
                baseLabel = "Yesterday (1d overdue)"
                color = .red
            case 0:
                baseLabel = "Today"
                color = .orange
            case 1:
                baseLabel = "Tomorrow"
                color = .orange
            case 2...6:
                baseLabel = "\(DateText.dueLabel(due)) (in \(days)d)"
                color = .primary
            default:
                baseLabel = DateText.dueLabel(due)
                color = .primary
            }
        } else {
            baseLabel = DateText.dueLabel(due)
            color = .primary
        }

        if let t = DateText.parseTime(entry.time) {
            return ("\(baseLabel) · \(t.formatted(.dateTime.hour().minute()))", color)
        }
        return (baseLabel, color)
    }

    private var durationText: String? {
        var parts: [String] = []
        if entry.minutes > 0 { parts.append("\(entry.minutes) min planned") }
        if entry.actualMinutes > 0 { parts.append("\(entry.actualMinutes) min actual") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var reminderText: String? {
        guard entry.kind.supportsReminders, let reminder = entry.reminder else { return nil }
        switch reminder.mode {
        case .dayBefore, .atDueTime:
            return reminder.mode.title
        case .custom:
            if let day = DateText.parseDay(reminder.customDate) {
                let dayStr = DateText.dueLabel(day)
                if let time = DateText.parseTime(reminder.customTime) {
                    return "\(dayStr) · \(time.formatted(.dateTime.hour().minute()))"
                }
                return dayStr
            }
            return reminder.mode.title
        }
    }

    private var hasLongNotes: Bool {
        trimmedNotes.count > 160 || trimmedNotes.components(separatedBy: .newlines).count > 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 13)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Divider().opacity(0.6)

            metadataSection
                .padding(.horizontal, 13)
                .padding(.vertical, 10)

            Divider().opacity(0.6)

            footerActions
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .frame(width: Self.cardWidth)
        .background(BubbleDetailCardBackdrop(cornerRadius: 14))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.85)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.5)
        )
    }

    // MARK: Header

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(isClearGlass ? Color(red: 0.72, green: 0.88, blue: 1.0) : BubbleColor.color(viewModel.colorHex))
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 0.7))
                .padding(.top, 4)

            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 3)
                .help("Position locked while card is open")

            Button {
                viewModel.onClose?()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close card (Esc)")
            .accessibilityLabel("Close bubble details")
        }
    }

    // MARK: Metadata & Notes

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            if isHighPriority {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.23, blue: 0.19))
                        .frame(width: 6.5, height: 6.5)
                    Text("High Priority")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(red: 0.90, green: 0.18, blue: 0.16))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Color.red.opacity(0.11), in: Capsule())
            }

            infoRow(icon: entry.kind.icon, text: kindAndSubjectText, color: .secondary)

            if let celestialSummary = viewModel.celestialSummary {
                infoRow(icon: "sparkles", text: celestialSummary, color: .secondary)
            }

            if let due = dueInfo {
                infoRow(icon: "calendar", text: due.text, color: due.color)
            }

            if let durationText {
                infoRow(icon: "clock", text: durationText, color: .secondary)
            }

            if let repeatRule = entry.repeatRule {
                infoRow(icon: "repeat", text: repeatRule.sentence, color: .secondary)
            }

            if let reminderText {
                infoRow(icon: "bell", text: reminderText, color: .secondary)
            }

            if !entry.activeTags.isEmpty {
                WrapLayout(spacing: 5, lineSpacing: 5) {
                    ForEach(entry.activeTags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.primary.opacity(0.85))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }
                .padding(.top, 1)
            }

            if !trimmedNotes.isEmpty {
                Divider().opacity(0.45).padding(.vertical, 2)
                if hasLongNotes {
                    ScrollView {
                        Text(trimmedNotes)
                            .font(.callout)
                            .foregroundStyle(.primary.opacity(0.90))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(height: 108)
                } else {
                    Text(trimmedNotes)
                        .font(.callout)
                        .foregroundStyle(.primary.opacity(0.90))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func infoRow(icon: String, text: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color == .primary ? .secondary : color)
                .frame(width: 14, alignment: .center)
            Text(text)
                .font(.callout)
                .foregroundStyle(color)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Footer Actions

    private var footerActions: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.onToggleComplete?()
            } label: {
                Label(entry.done ? "Reopen" : "Complete", systemImage: "checkmark.circle")
                    .font(.caption.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)

            Button {
                viewModel.onEdit?()
            } label: {
                Label("Edit", systemImage: "pencil")
                    .font(.caption.weight(.medium))
            }
            .controlSize(.small)

            Button {
                viewModel.onUnpin?()
            } label: {
                Image(systemName: "pin.slash")
                    .font(.caption.weight(.medium))
            }
            .controlSize(.small)
            .help("Unpin from desktop")
            .accessibilityLabel("Unpin from desktop")
        }
    }
}
