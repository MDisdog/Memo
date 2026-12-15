import SwiftUI

struct TaskTagChip: View {
    /// Either a built-in tag name or a custom tag typed by the user.
    let tag: String
    let selected: Bool
    var isChoice = false

    private var builtIn: TaskTag? { TaskTag(rawValue: tag) }

    private var tint: Color {
        switch builtIn {
        case .summative: .orange
        case .formative: .blue
        case .homework: .teal
        case .project: .purple
        default: Self.customTint(for: tag)
        }
    }

    private static let customPalette: [Color] = [
        .indigo, .pink, .green, .brown, .cyan, .mint, .red, .purple
    ]

    /// A stable colour per custom tag so the same tag keeps its look.
    static func customTint(for name: String) -> Color {
        var hash: UInt64 = 5381
        for scalar in name.lowercased().unicodeScalars {
            hash = (hash &* 33) &+ UInt64(scalar.value)
        }
        return customPalette[Int(hash % UInt64(customPalette.count))]
    }

    var body: some View {
        HStack(spacing: 4) {
            if isChoice {
                Image(systemName: selected ? "checkmark" : "plus")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            } else if builtIn == .summative {
                Image(systemName: "star.fill")
                    .font(.system(size: 8, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(tag)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, isChoice ? 8 : 7)
        .padding(.vertical, isChoice ? 6 : 3)
        .foregroundStyle(selected ? .primary : .secondary)
        .background(selected ? tint.opacity(0.18) : Color.primary.opacity(0.04), in: Capsule())
        .overlay(Capsule().strokeBorder(selected ? tint.opacity(0.42) : Color.primary.opacity(0.13)))
        .fixedSize()
    }
}

struct PressFeedback: ButtonStyle {
    var highlight = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(highlight && configuration.isPressed ? Color.accentColor.opacity(0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.975 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
