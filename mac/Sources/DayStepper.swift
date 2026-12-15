import SwiftUI

/// A date field whose stepper changes the day, with a calendar popover for
/// bigger jumps. The stock DatePicker stepper edits the field segment that has
/// focus, which defaults to the year; day-first is what people actually want.
struct DayStepper: View {
    @Binding var date: Date
    var label = "Date"
    @State private var showingCalendar = false

    private var title: String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                showingCalendar.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text(title)
                        .monospacedDigit()
                    Image(systemName: "calendar")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose \(label.lowercased())")
            .accessibilityLabel("\(label), \(title)")
            .popover(isPresented: $showingCalendar, arrowEdge: .bottom) {
                DatePicker("", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(14)
            }

            Stepper(onIncrement: { shift(1) }, onDecrement: { shift(-1) }) {
                EmptyView()
            }
            .labelsHidden()
            .fixedSize()
            .help("Next or previous day")
            .accessibilityLabel("\(label) stepper, next or previous day")
        }
    }

    private func shift(_ days: Int) {
        guard let next = DateText.calendar.date(byAdding: .day, value: days, to: date) else { return }
        date = next
    }
}

/// Wraps tag chips onto new lines instead of squeezing them into one row.
struct WrapLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
