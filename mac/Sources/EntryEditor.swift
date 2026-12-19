import SwiftUI

struct EditorRequest: Identifiable {
    var id = UUID()
    var entry: Entry
    var editing = false
}

struct EntryEditor: View {
    let request: EditorRequest
    @ObservedObject var store: PlannerStore
    var bubbleSettings: BubbleSettingsStore?
    let onSave: (Entry) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var titleFocused: Bool
    @State private var entry: Entry
    @State private var typeName: String
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var dueDate: Date
    @State private var dueTime: Date
    @State private var minutes: String
    @State private var actualMinutes: String
    @State private var linkedExam: String
    @State private var parentID: String
    @State private var hasReminder: Bool
    @State private var reminderMode: ReminderMode
    @State private var reminderDate: Date
    @State private var reminderTime: Date
    @State private var confirmDelete = false
    @State private var repeatChoice = ""
    @State private var newTag = ""
    @State private var addingTag = false
    @State private var pinnedToDesktop = false
    @State private var bubbleColorHex: String?
    @State private var celestialType: CelestialBodyType?

    init(request: EditorRequest, store: PlannerStore,
         bubbleSettings: BubbleSettingsStore? = nil,
         onSave: @escaping (Entry) -> Void) {
        self.request = request
        self.store = store
        self.bubbleSettings = bubbleSettings
        self.onSave = onSave
        let entry = request.entry
        _entry = State(initialValue: entry)
        _typeName = State(initialValue: entry.typeName)
        _hasDate = State(initialValue: entry.startsOn != nil)
        _hasTime = State(initialValue: !entry.time.isEmpty)
        _dueDate = State(initialValue: entry.startsOn ?? .now)
        _dueTime = State(initialValue: DateText.parseTime(entry.time) ?? .now)
        _minutes = State(initialValue: entry.minutes > 0 ? String(entry.minutes) : "")
        _actualMinutes = State(initialValue: entry.actualMinutes > 0 ? String(entry.actualMinutes) : "")
        let linkedExamExists = entry.examID.map { id in
            store.entries.contains { $0.id == id && $0.kind == .exam }
        } ?? false
        _linkedExam = State(initialValue: linkedExamExists ? entry.examID ?? "" : "")
        let parentExists = entry.parentID.map { id in
            store.entries.contains { $0.id == id && $0.kind.supportsTaskDetails }
        } ?? false
        _parentID = State(initialValue: parentExists ? entry.parentID ?? "" : "")
        _hasReminder = State(initialValue: entry.reminder != nil)
        _reminderMode = State(initialValue: entry.reminder?.mode ?? .dayBefore)
        let reminderDay = entry.reminder.flatMap { DateText.parseDay($0.customDate) }
            ?? entry.startsOn ?? .now
        _reminderDate = State(initialValue: reminderDay)
        let reminderClock = entry.reminder.flatMap { DateText.parseTime($0.customTime) }
            ?? DateText.parseTime(entry.time) ?? DateText.defaultTime
        _reminderTime = State(initialValue: reminderClock)
        _repeatChoice = State(initialValue: entry.repeatRule.map {
            "\($0.unit.rawValue):\($0.interval)"
        } ?? "")
        _pinnedToDesktop = State(initialValue: entry.pinnedToDesktop == true)
        _bubbleColorHex = State(initialValue: BubbleColor.normalize(entry.bubbleColorHex))
        _celestialType = State(initialValue: entry.resolvedCelestialOverride)
    }

    private var title: String { entry.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var selectedKind: EntryKind {
        EntryKind.builtInType(named: typeName.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .memo
    }
    private var selectedTags: [String] {
        var probe = entry
        probe.kind = selectedKind
        return probe.activeTags
    }

    private var visibleTags: [String] {
        store.allTags + selectedTags.filter { name in
            !store.allTags.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    private var trimmedNewTag: String {
        newTag.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var repeatChoices: [(tag: String, title: String)] {
        var choices: [(tag: String, title: String)] = [
            ("", "Never"),
            ("day:1", "Every day"),
            ("week:1", "Every week"),
            ("week:2", "Every 2 weeks"),
            ("month:1", "Every month"),
            ("month:3", "Every 3 months"),
            ("year:1", "Every year")
        ]
        if !repeatChoice.isEmpty, !choices.contains(where: { $0.tag == repeatChoice }) {
            choices.insert((repeatChoice, parsedRepeatRule?.summary ?? "Custom"), at: 1)
        }
        return choices
    }

    private var parsedRepeatRule: RepeatRule? {
        let parts = repeatChoice.split(separator: ":")
        guard parts.count == 2,
              let unit = RepeatUnit(rawValue: String(parts[0])),
              let interval = Int(parts[1]) else { return nil }
        return RepeatRule(unit: unit, interval: interval)
    }
    private var savedReminder: Reminder? {
        guard hasReminder else { return nil }
        var reminder = Reminder(mode: reminderMode)
        if reminderMode == .custom {
            reminder.customDate = DateText.day(reminderDate)
            reminder.customTime = DateText.time(reminderTime)
        }
        return reminder
    }
    private var reminderPreviewDate: Date? {
        guard hasDate, hasReminder else { return nil }
        var probe = entry
        probe.kind = selectedKind
        probe.date = DateText.day(dueDate)
        probe.time = hasTime ? DateText.time(dueTime) : ""
        probe.reminder = savedReminder
        return probe.reminderDate
    }
    private var reminderIsPast: Bool {
        guard let date = reminderPreviewDate else { return false }
        return date <= .now
    }
    private var reminderCaption: String {
        if reminderIsPast {
            return "This reminder time has already passed. Choose a future time to get a notification."
        }
        if store.remindersDenied {
            return "Notifications are off for Memo. Turn them on in System Settings to receive reminders."
        }
        if let date = reminderPreviewDate {
            return "Memo will notify you on \(date.formatted(date: .abbreviated, time: .shortened)), even after you quit."
        }
        return "Memo sends a local notification even after you quit."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(request.editing ? "Edit entry" : "New entry")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Title").font(.subheadline.weight(.semibold))
                    TextField("Title", text: $entry.title, prompt: Text("Enter a title"))
                        .labelsHidden()
                        .accessibilityLabel("Title")
                        .font(.title3)
                        .controlSize(.large)
                        .focused($titleFocused)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    HStack(spacing: 20) {
                        suggestionField("Type", text: $typeName, prompt: "Choose or enter a type",
                                        suggestions: EntryKind.builtInTypes.map(\.title) + store.customTypes)
                        suggestionField("Subject", text: $entry.subject, prompt: "Choose or enter a subject",
                                        suggestions: store.subjects)
                    }

                    Divider()
                    schedule
                    if selectedKind.supportsTaskDetails {
                        Divider()
                        attachment
                    }
                    if selectedKind.supportsTags {
                        Divider()
                        tagging
                    }
                    Divider()
                    desktopBubble
                    Divider()
                    notes
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 18)
            }
            .frame(height: 460)

            Divider()

            HStack(spacing: 10) {
                if request.editing {
                    Button("Delete…", role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(request.editing ? "Save changes" : "Create entry", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(title.isEmpty)
            }
            .controlSize(.large)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .frame(width: 580)
        .onAppear { titleFocused = true }
        .confirmationDialog("Delete “\(entry.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete entry", role: .destructive) {
                if store.delete(entry.id) { dismiss() }
            }
        } message: {
            Text("This entry will be removed from your planner. You can undo the deletion right after.")
        }
        .alert("Memo", isPresented: Binding(
            get: { store.message != nil },
            set: { if !$0 { store.message = nil } }
        )) {
            Button("OK", role: .cancel) { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }

    private func suggestionField(_ label: String, text: Binding<String>, prompt: String,
                                 suggestions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                TextField(label, text: text, prompt: Text(prompt))
                    .labelsHidden()
                    .accessibilityLabel(label)
                    .controlSize(.large)
                Menu {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) { text.wrappedValue = suggestion }
                    }
                    if !text.wrappedValue.isEmpty {
                        Divider()
                        Button("Clear \(label.lowercased())") { text.wrappedValue = "" }
                    }
                } label: {
                    Label("Choose \(label.lowercased())", systemImage: "chevron.down")
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Choose \(label.lowercased())")
            }
        }
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle(selectedKind.supportsTaskDetails ? "Add due date" : "Add date", isOn: $hasDate)
                Spacer()
                DayStepper(date: $dueDate, label: selectedKind.dateLabel)
                    .disabled(!hasDate)
            }
            if hasDate {
                HStack {
                    Toggle("Add a time", isOn: $hasTime)
                    Spacer()
                    DatePicker("Time", selection: $dueTime, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .accessibilityLabel("Time")
                        .disabled(!hasTime)
                }
            }
            if selectedKind.supportsRepeat {
                repeatRow
            }
            if selectedKind == .study {
                studyDetails
            }
            if selectedKind.supportsReminders {
                reminders
            }
        }
    }

    private var studyDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Planned duration")
                Spacer()
                minuteField($minutes, label: "Planned minutes")
                Text("min").foregroundStyle(.secondary)
            }
            HStack {
                Text("Actual duration")
                Spacer()
                minuteField($actualMinutes, label: "Actual minutes")
                Text("min").foregroundStyle(.secondary)
            }
            if !store.examEntries.isEmpty {
                HStack {
                    Text("Review for")
                    Spacer()
                    Picker("Review for", selection: $linkedExam) {
                        Text("Not linked").tag("")
                        ForEach(store.examEntries) { exam in
                            Text(exam.title).tag(exam.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 300, alignment: .trailing)
                }
            }
            Text("Linked reviews are counted against their exam’s planned and actual review time.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func minuteField(_ value: Binding<String>, label: String) -> some View {
        TextField(label, text: value, prompt: Text("0"))
            .labelsHidden()
            .frame(width: 70)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(label)
            .onChange(of: value.wrappedValue) { _, newValue in
                let digits = newValue.filter { "0123456789".contains($0) }
                let corrected = digits.isEmpty ? "" : String(min(Int(digits) ?? 1440, 1440))
                if value.wrappedValue != corrected { value.wrappedValue = corrected }
            }
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Toggle("Remind me", isOn: $hasReminder)
                    .disabled(!hasDate)
                Spacer()
                if hasDate && hasReminder {
                    Picker("Reminder", selection: $reminderMode) {
                        ForEach(ReminderMode.allCases) { mode in
                            Text(mode.shortTitle).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 250)
                    .accessibilityLabel("Reminder timing")
                }
            }
            if !hasDate {
                Text("Add a date to schedule a reminder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if hasReminder {
                if reminderMode == .custom {
                    HStack(spacing: 12) {
                        DayStepper(date: $reminderDate, label: "Reminder date")
                        DatePicker("Reminder time", selection: $reminderTime, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityLabel("Reminder time")
                    }
                }
                Text(reminderCaption)
                    .font(.caption)
                    .foregroundStyle(reminderIsPast || store.remindersDenied ? Color.orange : Color.secondary)
                if store.remindersDenied {
                    Button("Open Notification Settings…") { store.openNotificationSettings() }
                        .font(.caption)
                }
            }
        }
    }

    private var attachment: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Attached to").font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Attached to", selection: $parentID) {
                    Text("Not attached").tag("")
                    ForEach(store.parentCandidates(for: entry)) { parent in
                        Text(parent.title).tag(parent.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 300, alignment: .trailing)
                .accessibilityLabel("Attached to")
            }
            if let summary = store.attachedSummary(for: entry) {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Attached tasks stay in the planner as separate entries with their own dates.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var tagging: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Tags").font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if selectedTags.contains(where: {
                $0.caseInsensitiveCompare(TaskTag.summative.rawValue) == .orderedSame
            }) {
                LabeledContent("Priority", value: "High · Summative")
            } else {
                Picker("Priority", selection: $entry.priority) {
                    ForEach(EntryPriority.allCases) { priority in Text(priority.rawValue).tag(priority) }
                }
            }
            WrapLayout(spacing: 6, lineSpacing: 7) {
                ForEach(visibleTags, id: \.self) { tag in
                    let selected = selectedTags.contains {
                        $0.caseInsensitiveCompare(tag) == .orderedSame
                    }
                    Button {
                        toggleTag(tag)
                    } label: {
                        TaskTagChip(tag: tag, selected: selected, isChoice: true)
                    }
                    .buttonStyle(PressFeedback())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Button {
                    addingTag.toggle()
                    newTag = ""
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .semibold))
                        Text("New tag")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .foregroundStyle(.secondary)
                    .background(Color.primary.opacity(0.04), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.13)))
                    .fixedSize()
                }
                .buttonStyle(PressFeedback())
                .help("Add a custom tag")
                .accessibilityLabel("Add a custom tag")
            }
            if addingTag {
                HStack(spacing: 8) {
                    TextField("Tag name", text: $newTag)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                        .onSubmit(addTypedTag)
                        .accessibilityLabel("New tag name")
                    Button("Add", action: addTypedTag)
                        .disabled(trimmedNewTag.isEmpty)
                    Button("Cancel") {
                        addingTag = false
                        newTag = ""
                    }
                }
                .controlSize(.small)
            }
            Text(selectedKind == .exam
                 ? "Summative marks an exam that counts toward your transcript and sets high priority."
                 : "Summative counts toward your transcript and sets high priority.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func toggleTag(_ tag: String) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            var tags = selectedTags
            if let index = tags.firstIndex(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                tags.remove(at: index)
            } else {
                tags.append(TaskTag.canonical(tag) ?? tag)
            }
            entry.tags = tags.isEmpty ? nil : tags
        }
    }

    private func addTypedTag() {
        let name = trimmedNewTag
        guard !name.isEmpty else { return }
        let tag = TaskTag.canonical(name) ?? String(name.prefix(40))
        var tags = selectedTags
        if !tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            tags.append(tag)
            entry.tags = tags
        }
        newTag = ""
        addingTag = false
    }

    private var repeatRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Repeat")
                Spacer()
                Picker("Repeat", selection: $repeatChoice) {
                    ForEach(repeatChoices, id: \.tag) { choice in
                        Text(choice.title).tag(choice.tag)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 200, alignment: .trailing)
                .disabled(!hasDate)
            }
            if !hasDate {
                Text("Add a due date to repeat this entry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !repeatChoice.isEmpty {
                Text("Completing this entry keeps it in Completed and schedules the next one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Pin-to-desktop toggle, inline color swatch selector, and live desktop preview.
    private var desktopBubble: some View {
        let mode = bubbleSettings?.settings.displayMode ?? .bubbles
        let isStickyMode = mode == .stickies
        let isStarMode = mode == .stars
        let swatches = isStickyMode ? StickyColor.swatches : BubbleColor.swatches
        let fallbackHex = isStickyMode
            ? (bubbleSettings?.settings.sticky.defaultColorHex ?? StickyColor.defaultHex)
            : (bubbleSettings?.settings.defaultColorHex ?? BubbleColor.defaultHex)
        let modeDescription: String = switch mode {
        case .stickies: "Displays as a customizable sticky note on your desktop while open."
        case .stars: "Displays as a celestial body obeying gravity & orbits on your desktop while open."
        case .bubbles: "Displays as a floating translucent bubble on your desktop while open."
        }

        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $pinnedToDesktop) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pin to desktop")
                    Text(modeDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .accessibilityHint(modeDescription)

            if pinnedToDesktop {
                if isStarMode {
                    starAppearancePicker
                } else {
                    HStack(spacing: 8) {
                        Text("Color")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Button {
                            bubbleColorHex = nil
                        } label: {
                            Text("Default")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    bubbleColorHex == nil ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        bubbleColorHex == nil ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.12)
                                    )
                                )
                        }
                        .buttonStyle(.plain)

                        ForEach(swatches) { swatch in
                            swatchButton(
                                hex: swatch.hex,
                                label: swatch.name,
                                size: 18,
                                isSelected: bubbleColorHex == swatch.hex
                            ) {
                                bubbleColorHex = swatch.hex
                            }
                        }

                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { BubbleColor.color(bubbleColorHex ?? fallbackHex) },
                                set: { picked in
                                    if let hex = BubbleColor.hex(from: picked) {
                                        bubbleColorHex = hex
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .help("Choose any custom desktop color")
                    }

                    if let bubbleSettings {
                        if isStickyMode {
                            StickyPreviewBadge(entry: previewEntry, settings: bubbleSettings.settings)
                        } else {
                            BubblePreviewBadge(entry: previewEntry, settings: bubbleSettings.settings)
                        }
                    }
                }
            }
        }
    }

    private var starAppearancePicker: some View {
        let autoResolved = CelestialMassResolver.autoType(for: previewEntry)
        let activeType = celestialType ?? autoResolved
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Celestial body")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker("Celestial body", selection: $celestialType) {
                    Text("Auto (\(autoResolved.title) · \(autoResolved.chineseName))")
                        .tag(Optional<CelestialBodyType>.none)
                    Divider()
                    ForEach(CelestialBodyType.allCases) { body in
                        Text("\(body.title) (\(body.chineseName) · \(body.realWorldMassLabel))")
                            .tag(Optional(body))
                    }
                }
                .labelsHidden()
            }

            HStack(spacing: 12) {
                ZStack {
                    CosmicPreviewBackdrop()
                    StarFaceView(
                        entry: previewEntry,
                        type: activeType,
                        diameter: 46,
                        showTitle: false,
                        seed: StarMetrics.deterministicSeed(for: entry.id)
                    )
                }
                .frame(width: 82, height: 82)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.quaternary, lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(activeType.displayName)
                        .font(.callout.weight(.semibold))
                    Text("Real-world mass: \(activeType.realWorldMassLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(celestialType == nil
                         ? "Auto-assigned by priority and due date — more urgent tasks become heavier bodies."
                         : "Custom appearance override. Switch back to Auto to match real-world mass by urgency.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The entry as it would be saved, used for the live bubble preview.
    private var previewEntry: Entry {
        var probe = entry
        probe.title = title.isEmpty ? "Untitled" : title
        probe.kind = selectedKind
        probe.date = hasDate ? DateText.day(dueDate) : ""
        probe.time = hasDate && hasTime ? DateText.time(dueTime) : ""
        probe.priority = selectedKind.supportsPriority ? entry.priority : .normal
        let tags = selectedTags
        probe.tags = tags.isEmpty ? nil : tags
        probe.bubbleColorHex = bubbleColorHex
        probe.celestialType = celestialType?.rawValue
        return probe
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Notes").font(.subheadline.weight(.semibold))
            TextEditor(text: $entry.notes)
                .font(.body)
                .frame(height: 86)
                .padding(5)
                .background(.background, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                .accessibilityLabel("Notes")
        }
    }

    private func save() {
        guard !title.isEmpty else { return }
        var updated = entry
        updated.title = title
        updated.kind = selectedKind
        let typedName = typeName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.customType = selectedKind == .memo && !typedName.isEmpty
            ? store.customTypes.first { $0.caseInsensitiveCompare(typedName) == .orderedSame } ?? typedName
            : nil
        let subject = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.subject = store.subjects.first { $0.caseInsensitiveCompare(subject) == .orderedSame } ?? subject
        updated.date = hasDate ? DateText.day(dueDate) : ""
        updated.time = hasDate && hasTime ? DateText.time(dueTime) : ""
        updated.minutes = selectedKind == .study ? Int(minutes) ?? 0 : 0
        updated.actualMinutes = selectedKind == .study ? Int(actualMinutes) ?? 0 : 0
        updated.examID = selectedKind == .study && !linkedExam.isEmpty ? linkedExam : nil
        updated.parentID = selectedKind.supportsTaskDetails && !parentID.isEmpty ? parentID : nil
        updated.priority = selectedKind.supportsPriority ? entry.priority : .normal
        let tags = updated.activeTags
        updated.tags = tags.isEmpty ? nil : tags
        updated.repeatRule = selectedKind.supportsRepeat && hasDate ? parsedRepeatRule : nil
        updated.reminder = hasDate && hasReminder && selectedKind.supportsReminders ? savedReminder : nil
        updated.notes = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.pinnedToDesktop = pinnedToDesktop ? true : nil
        updated.bubbleColorHex = BubbleColor.normalize(bubbleColorHex)
        updated.celestialType = celestialType?.rawValue
        updated.sample = false
        if store.save(updated, replacing: request.editing ? entry.id : nil) {
            onSave(updated)
            dismiss()
        }
    }
}
