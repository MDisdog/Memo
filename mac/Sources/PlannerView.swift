import AppKit
import SwiftUI

enum PlannerSection: String, CaseIterable, Identifiable {
    case today, week, projects, all, tasks, exams, study, calendar, completed

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .week: "This week"
        case .projects: "Projects"
        case .all: "All entries"
        case .tasks: "Tasks"
        case .exams: "Exams"
        case .study: "Study"
        case .calendar: "Calendar"
        case .completed: "Completed"
        }
    }

    var icon: String {
        switch self {
        case .today: "sun.max"
        case .week: "calendar.day.timeline.left"
        case .projects: "folder"
        case .all: "list.bullet.rectangle"
        case .tasks: "checklist"
        case .exams: "doc.text"
        case .study: "book"
        case .calendar: "calendar"
        case .completed: "checkmark.circle"
        }
    }

    var kind: EntryKind? {
        switch self {
        case .tasks: .task
        case .exams: .exam
        case .study: .study
        default: nil
        }
    }
}

struct PlannerView: View {
    @ObservedObject var store: PlannerStore
    @ObservedObject var bubbleSettings: BubbleSettingsStore
    @ObservedObject var updater: AppUpdater
    let tiltProvider: BubbleTiltProvider
    var bubbleCoordinator: BubbleAppCoordinator?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    @State private var selection: PlannerSection?
    @State private var search = ""
    @State private var subject = ""
    @State private var tagFilter: String?
    @State private var editor: EditorRequest?
    @State private var selectedDay = Date.now
    @State private var month = Date.now
    @State private var isShowingBubbleSettings = false
    @State private var colorPickerEntry: Entry?

    @MainActor
    init(store: PlannerStore, bubbleSettings: BubbleSettingsStore,
         tiltProvider: BubbleTiltProvider, bubbleCoordinator: BubbleAppCoordinator? = nil,
         updater: AppUpdater? = nil,
         initialSection: PlannerSection = .all) {
        _store = ObservedObject(wrappedValue: store)
        _bubbleSettings = ObservedObject(wrappedValue: bubbleSettings)
        _updater = ObservedObject(wrappedValue: updater ?? AppUpdater())
        self.tiltProvider = tiltProvider
        self.bubbleCoordinator = bubbleCoordinator
        _selection = State(initialValue: initialSection)
    }

    private var section: PlannerSection { selection ?? .all }
    private var searchText: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var todayKey: String { DateText.day(.now) }
    private var weekInterval: DateInterval { DateText.weekInterval(containing: .now) }
    private var weekDays: [Date] {
        (0..<7).compactMap { DateText.calendar.date(byAdding: .day, value: $0, to: weekInterval.start) }
    }

    private var matchingEntries: [Entry] {
        store.entries.filter { entry in
            entry.matches(searchText)
                && (subject.isEmpty || entry.subject == subject)
                && (tagFilter == nil || entry.hasTag(tagFilter!))
        }
    }

    private var entries: [Entry] {
        let filtered = matchingEntries.filter { entry in
            entry.done == (section == .completed) && (section.kind == nil || entry.kind == section.kind)
        }
        let scoped: [Entry]
        switch section {
        case .today:
            scoped = filtered.filter { $0.date.isEmpty || $0.date <= todayKey }
        case .week:
            scoped = filtered.filter { entry in
                guard let date = entry.startsOn else { return false }
                return date >= weekInterval.start && date < weekInterval.end
            }
        case .projects:
            scoped = filtered.filter { $0.hasTag(TaskTag.project.rawValue) }
        default:
            scoped = filtered
        }
        return sorted(scoped)
    }

    private func sorted(_ items: [Entry]) -> [Entry] {
        items.sorted { a, b in
            let aDate = a.date.isEmpty ? "~" : a.date
            let bDate = b.date.isEmpty ? "~" : b.date
            if aDate != bDate { return section == .completed ? aDate > bDate : aDate < bDate }
            if !a.done && a.effectivePriority != b.effectivePriority { return a.effectivePriority == .high }
            if a.time != b.time { return a.time < b.time }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    private var progressText: String {
        let calendar = DateText.calendar
        let today = DateText.startOfDay(.now)
        if section == .all, store.entries.isEmpty {
            return Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        switch section {
        case .today:
            let todays = matchingEntries.filter { entry in
                entry.date == todayKey
                    || (entry.date.isEmpty && !entry.done && entry.kind.supportsTaskDetails)
            }
            let done = todays.filter(\.done).count
            let dateText = Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())
            if todays.isEmpty { return "\(dateText) · nothing planned" }
            return "\(dateText) · \(done) of \(todays.count) done"
        case .week:
            let weekEntries = matchingEntries.filter { entry in
                guard let date = entry.startsOn else { return false }
                return date >= weekInterval.start && date < weekInterval.end
            }
            let end = weekInterval.end.addingTimeInterval(-1)
            let range = "\(weekInterval.start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.month(.abbreviated).day()))"
            var parts = ["\(weekEntries.count) \(weekEntries.count == 1 ? "entry" : "entries")"]
            let exams = weekEntries.filter { $0.kind == .exam }.count
            if exams > 0 { parts.append("\(exams) exam\(exams == 1 ? "" : "s")") }
            let done = weekEntries.filter(\.done).count
            if done > 0 { parts.append("\(done) done") }
            let planned = weekEntries.filter { $0.kind == .study }.reduce(0) { $0 + $1.minutes }
            if planned > 0 { parts.append("\(planned) min study planned") }
            return "\(range) · \(parts.joined(separator: " · "))"
        case .exams:
            if let exam = entries.first(where: { ($0.startsOn ?? .distantPast) >= today }),
               let date = exam.startsOn,
               let days = calendar.dateComponents([.day], from: today, to: date).day {
                if days == 0 { return "Next exam today" }
                return "Next exam in \(days) \(days == 1 ? "day" : "days")"
            }
            return "\(entries.count) \(entries.count == 1 ? "exam" : "exams")"
        case .study:
            let weekStudies = matchingEntries.filter { entry in
                entry.kind == .study && entry.startsOn.map { $0 >= weekInterval.start && $0 < weekInterval.end } == true
            }
            let planned = weekStudies.reduce(0) { $0 + $1.minutes }
            let actual = weekStudies.reduce(0) { $0 + $1.actualMinutes }
            if planned > 0 || actual > 0 {
                return "\(planned) min planned · \(actual) min actual this week"
            }
            return "\(entries.count) \(entries.count == 1 ? "entry" : "entries")"
        case .projects:
            return "\(entries.count) \(entries.count == 1 ? "project" : "projects")"
        case .calendar:
            return ""
        default:
            return "\(entries.count) \(entries.count == 1 ? "entry" : "entries")"
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                header
                Divider()
                if section == .calendar {
                    ScrollView {
                        calendarContents
                            .padding(.horizontal, 26)
                            .padding(.vertical, 17)
                    }
                } else if entries.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            entryList
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 12)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .overlay(alignment: .bottom) {
                if store.pendingUndo != nil {
                    undoBanner
                } else {
                    updateBanner
                }
            }
            .searchable(text: $search, placement: .toolbar, prompt: "Search in this view")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: addEntry) {
                        Label("New entry", systemImage: "plus")
                    }
                    .help("New entry (⌘N)")
                }
                if bubbleSettings.settings.displayMode == .stickies && bubbleSettings.settings.bubblesEnabled {
                    ToolbarItem(placement: .automatic) {
                        Button {
                            NotificationCenter.default.post(name: BubbleAppNotification.arrangeBubbles, object: nil)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "rectangle.3.group")
                                Text("Rearrange Stickies")
                            }
                        }
                        .disabled(store.pinnedEntries.isEmpty)
                        .help("Rearrange desktop stickies by priority and deadline (⌥⌘B)")
                        .accessibilityLabel("Rearrange Stickies")
                    }
                }
                ToolbarItem(placement: .automatic) {
                    let mode = bubbleSettings.settings.displayMode
                    let hasPinned = !store.pinnedEntries.isEmpty
                    let symbol: String = switch mode {
                    case .stickies: hasPinned ? "square.text.square.fill" : "square.text.square"
                    case .stars: "sparkles"
                    case .bubbles: hasPinned ? "circle.circle.fill" : "circle.circle"
                    }
                    let labelTitle: String = switch mode {
                    case .stickies: "Desktop Stickies"
                    case .stars: "Star Mode"
                    case .bubbles: "Desktop Bubbles"
                    }
                    Button {
                        isShowingBubbleSettings = true
                    } label: {
                        Label(labelTitle, systemImage: symbol)
                    }
                    .help("Desktop Bubbles, Stickies & Star Mode settings")
                    .accessibilityLabel("Desktop Bubbles, Stickies and Star Mode settings")
                }
            }
        }
        .sheet(item: $editor) { request in
            EntryEditor(request: request, store: store, bubbleSettings: bubbleSettings) { saved in
                if let kind = section.kind, saved.kind != kind { selection = .all }
            }
        }
        .sheet(isPresented: $store.isShowingVersions) {
            VersionsView(store: store)
        }
        .sheet(isPresented: $updater.isShowingSheet) {
            AppUpdateSheet(updater: updater)
        }
        .sheet(isPresented: $isShowingBubbleSettings) {
            BubbleSettingsView(
                settingsStore: bubbleSettings,
                tiltProvider: tiltProvider,
                store: store,
                stickyStateStore: bubbleCoordinator?.stickyStateStore ?? StickyStateStore()
            )
        }
        .sheet(item: $colorPickerEntry) { entry in
            let isStickies = bubbleSettings.settings.displayMode == .stickies
            let defaultHex = isStickies
                ? bubbleSettings.settings.sticky.defaultColorHex
                : bubbleSettings.settings.defaultColorHex
            BubbleColorPicker(
                entry: entry,
                defaultHex: defaultHex,
                isStickyMode: isStickies
            ) { hex in
                store.setBubbleColor(entry.id, hex: hex)
                if isStickies {
                    bubbleCoordinator?.stickyStateStore.update(entry.id) { $0.colorHex = nil }
                }
            }
        }
        .onAppear {
            store.attachUndoManager(undoManager)
            if let pendingSection = bubbleCoordinator?.consumePendingSection() {
                selection = pendingSection
            }
            if let pendingID = bubbleCoordinator?.consumePendingFocusEntryID(),
               let entry = store.entries.first(where: { $0.id == pendingID }) {
                editor = EditorRequest(entry: entry, editing: true)
            } else if bubbleCoordinator?.consumePendingOpenSettings() == true {
                isShowingBubbleSettings = true
            } else if bubbleCoordinator?.consumePendingNewEntry() == true {
                addEntry()
            }
        }
        .task(id: undoManager.map(ObjectIdentifier.init)) {
            store.attachUndoManager(undoManager)
        }
        .onReceive(NotificationCenter.default.publisher(for: MemoAppNotification.newEntry)) { _ in
            addEntry()
        }
        .onReceive(NotificationCenter.default.publisher(for: MemoAppNotification.selectSection)) { notification in
            guard let raw = notification.userInfo?["section"] as? String,
                  let next = PlannerSection(rawValue: raw) else { return }
            selection = next
        }
        .onReceive(NotificationCenter.default.publisher(for: BubbleAppNotification.openSettings)) { _ in
            isShowingBubbleSettings = true
        }
        .onReceive(NotificationCenter.default.publisher(for: BubbleAppNotification.focusEntry)) { notification in
            guard let entryID = notification.userInfo?["entryID"] as? String,
                  let entry = store.entries.first(where: { $0.id == entryID }) else { return }
            editor = EditorRequest(entry: entry, editing: true)
        }
        .alert("Memo", isPresented: Binding(
            get: {
                editor == nil && !store.isShowingVersions
                    && !isShowingBubbleSettings && colorPickerEntry == nil && store.message != nil
            },
            set: { if !$0 { store.message = nil } }
        )) {
            Button("OK", role: .cancel) { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: store.pendingUndo)
        .task { await store.prepareReminders() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshReminders()
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section("Planner") {
                ForEach(PlannerSection.allCases) { item in
                    Label(item.title, systemImage: item.icon)
                        .badge(badge(for: item) ?? 0)
                        .tag(item)
                }
            }
            Section("Safety") {
                Button {
                    store.presentVersions()
                } label: {
                    Label("Restore version", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.plain)
                .help("Restore one of Memo’s automatic backups")
            }
        }
        .listStyle(.sidebar)
    }

    private func badge(for section: PlannerSection) -> Int? {
        let open = store.entries.filter { !$0.done }
        switch section {
        case .today:
            return open.filter { $0.date.isEmpty || $0.date <= todayKey }.count
        case .projects:
            return open.filter { $0.hasTag(TaskTag.project.rawValue) }.count
        case .all:
            return open.count
        case .tasks:
            return open.filter { $0.kind == .task }.count
        case .exams:
            return open.filter { $0.kind == .exam }.count
        case .study:
            return open.filter { $0.kind == .study }.count
        default:
            return nil
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.title)
                    .font(.system(size: 28, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if section != .calendar {
                    Text(progressText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                subjectMenu
                tagMenu
                if !subject.isEmpty || tagFilter != nil {
                    Button {
                        subject = ""
                        tagFilter = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear filters")
                    .accessibilityLabel("Clear filters")
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var subjectMenu: some View {
        Menu {
            menuChoice("All subjects", checked: subject.isEmpty) { subject = "" }
            Divider()
            ForEach(store.subjects, id: \.self) { name in
                menuChoice(name, checked: subject == name) { subject = name }
            }
        } label: {
            filterChip("book.closed", subject.isEmpty ? "All subjects" : subject, active: !subject.isEmpty)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Filter by subject")
        .accessibilityLabel("Filter by subject, \(subject.isEmpty ? "all subjects" : subject)")
    }

    private var tagMenu: some View {
        Menu {
            menuChoice("All tags", checked: tagFilter == nil) { tagFilter = nil }
            Divider()
            ForEach(store.allTags, id: \.self) { tag in
                menuChoice(tag, checked: tagFilter?.caseInsensitiveCompare(tag) == .orderedSame) {
                    tagFilter = tag
                }
            }
        } label: {
            filterChip("tag", tagFilter ?? "All tags", active: tagFilter != nil)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Filter by tag")
        .accessibilityLabel("Filter by tag, \(tagFilter ?? "all tags")")
    }

    @ViewBuilder
    private func menuChoice(_ title: String, checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if checked {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func filterChip(_ icon: String, _ text: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
            Text(text)
                .lineLimit(1)
        }
        .font(.callout)
        .foregroundStyle(active ? Color.primary : Color.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(active ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(active ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.09)))
    }

    private var emptyState: some View {
        let filtered = !searchText.isEmpty || !subject.isEmpty || tagFilter != nil
        let title = switch section {
        case .today: "Nothing planned for today"
        case .week: "Nothing scheduled this week"
        case .projects: "No projects yet"
        case .tasks: "No tasks yet"
        case .exams: "No exams yet"
        case .study: "No study sessions yet"
        case .completed: "No completed entries yet"
        default: "No entries yet"
        }
        return VStack(spacing: 10) {
            Image(systemName: filtered ? "magnifyingglass" : section.icon)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(filtered ? "No matching entries" : title)
                .font(.title3.weight(.semibold))
            if filtered {
                Button("Clear filters") { search = ""; subject = ""; tagFilter = nil }
            } else if section == .completed {
                Text("Entries you mark complete appear here.").foregroundStyle(.secondary)
            } else if section == .today {
                Text("Entries due today, overdue items and undated tasks appear here.")
                    .foregroundStyle(.secondary)
                Button("Add an entry", action: addEntry)
            } else if section == .week {
                Text("Entries due in the current week appear here.").foregroundStyle(.secondary)
                Button("Add an entry", action: addEntry)
            } else if section == .projects {
                Text("Entries tagged Project appear here. Add the tag from any task, exam or memo.")
                    .foregroundStyle(.secondary)
                Button("Add a project entry", action: addEntry)
            } else {
                Button("Add \(section.kind?.title.lowercased() ?? "an entry")", action: addEntry)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var entryList: some View {
        switch section {
        case .completed:
            rows(entries)
        case .today:
            group("Overdue", entries: entries.filter { !$0.date.isEmpty && $0.date < todayKey })
            group("Today", entries: entries.filter { $0.date == todayKey })
            group("No date", entries: entries.filter { $0.date.isEmpty })
        case .week:
            ForEach(weekDays, id: \.self) { day in
                let key = DateText.day(day)
                group(weekLabel(for: day), entries: entries.filter { $0.date == key })
            }
        default:
            group("Overdue", entries: entries.filter { !$0.date.isEmpty && $0.date < todayKey })
            group("Today", entries: entries.filter { $0.date == todayKey })
            group("Upcoming", entries: entries.filter { $0.date > todayKey })
            group("No date", entries: entries.filter { $0.date.isEmpty })
        }
    }

    private func weekLabel(for day: Date) -> String {
        let prefix = DateText.calendar.isDateInToday(day) ? "Today · " : ""
        return prefix + day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    @ViewBuilder
    private func group(_ title: String, entries: [Entry]) -> some View {
        if !entries.isEmpty {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 9)
                .padding(.bottom, 5)
            rows(entries)
            Spacer().frame(height: 10)
        }
    }

    private func rows(_ entries: [Entry]) -> some View {
        ForEach(entries) { entry in
            EntryRow(
                entry: entry,
                reviewSummary: reviewText(for: entry),
                linkedExamTitle: entry.isReview ? store.examTitle(for: entry) : nil,
                parentTitle: store.parentTitle(for: entry),
                attachedSummary: store.attachedSummary(for: entry),
                addAttached: entry.kind.supportsTaskDetails && !entry.done ? {
                    addAttachedTask(to: entry)
                } : nil,
                planToday: section == .today && entry.date.isEmpty ? {
                    store.planForToday(entry.id)
                } : nil,
                scheduleReview: entry.kind == .exam ? {
                    scheduleReview(for: entry)
                } : nil,
                togglePin: !entry.done ? { togglePin(for: entry) } : nil,
                pickBubbleColor: !entry.done ? { colorPickerEntry = entry } : nil,
                toggle: {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        store.toggle(entry.id)
                    }
                },
                edit: {
                    editor = EditorRequest(entry: entry, editing: true)
                }
            )
            if entry.id != entries.last?.id { Divider().opacity(0.65) }
        }
    }

    private func reviewText(for entry: Entry) -> String? {
        guard entry.kind == .exam else { return nil }
        let summary = store.reviewSummary(for: entry)
        return summary.count > 0 ? summary.text : nil
    }

    private var calendarContents: some View {
        let agenda = matchingEntries.filter { $0.date == DateText.day(selectedDay) }
            .sorted { ($0.time, $0.title) < ($1.time, $1.title) }
        return VStack(alignment: .leading, spacing: 16) {
            MonthGrid(month: $month, selection: $selectedDay, eventDays: Set(matchingEntries.map(\.date)))
            Divider()
            HStack {
                Text(selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Add entry", action: addEntry)
            }
            if agenda.isEmpty {
                Text("Nothing scheduled.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) { rows(agenda) }
            }
        }
    }

    private func addEntry() {
        guard editor == nil else { return }
        var entry: Entry
        if section == .projects {
            entry = Entry(kind: .task, subject: subject)
            entry.tags = [TaskTag.project.rawValue]
        } else {
            entry = Entry(kind: section.kind ?? .memo, subject: subject)
        }
        if section == .calendar { entry.date = DateText.day(selectedDay) }
        if section == .today || section == .week { entry.date = todayKey }
        editor = EditorRequest(entry: entry)
    }

    private func scheduleReview(for exam: Entry) {
        var review = Entry(title: "Review: \(exam.title)", kind: .study, subject: exam.subject)
        review.date = todayKey
        review.minutes = 30
        review.examID = exam.id
        editor = EditorRequest(entry: review)
    }

    private func togglePin(for entry: Entry) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            store.togglePin(entry.id)
        }
    }

    private func addAttachedTask(to parent: Entry) {
        var task = Entry(kind: .task, subject: parent.subject)
        task.parentID = parent.id
        editor = EditorRequest(entry: task)
    }

    private var undoBanner: some View {
        Group {
            if let pending = store.pendingUndo {
                HStack(spacing: 12) {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("“\(pending.title)” deleted.")
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Undo") { store.undo() }
                    Button {
                        store.dismissUndoBanner()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss")
                    .accessibilityLabel("Dismiss undo banner")
                }
                .font(.callout)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var updateBanner: some View {
        Group {
            if let update = updater.availableUpdate, !updater.isBannerDismissed {
                HStack(spacing: 12) {
                    if updater.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }

                    Text(updateBannerText(for: update))
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    if !updater.isBusy {
                        Button("Details") {
                            updater.isShowingSheet = true
                        }
                        Button("Update & Relaunch") {
                            updater.installUpdate(update)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            updater.dismissBanner()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                        .accessibilityLabel("Dismiss update banner")
                    }
                }
                .font(.callout)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func updateBannerText(for update: AvailableUpdate) -> String {
        switch updater.status {
        case .downloading:
            return "Downloading Memo \(update.version.displayString)…"
        case .installing:
            return "Installing Memo \(update.version.displayString)…"
        default:
            return "Memo \(update.version.displayString) is available"
        }
    }
}

struct EntryRow: View {
    let entry: Entry
    var reviewSummary: String?
    var linkedExamTitle: String?
    var parentTitle: String?
    var attachedSummary: String?
    var addAttached: (() -> Void)?
    var planToday: (() -> Void)?
    var scheduleReview: (() -> Void)?
    var togglePin: (() -> Void)?
    var pickBubbleColor: (() -> Void)?
    let toggle: () -> Void
    let edit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager

    private var secondaryText: String {
        switch entry.kind {
        case .exam:
            return entry.subject
        case .study where entry.isReview:
            var parts: [String] = []
            if !entry.subject.isEmpty { parts.append(entry.subject) }
            if let linkedExamTitle { parts.append("for \(linkedExamTitle)") }
            if entry.minutes > 0 { parts.append("\(entry.minutes) min planned") }
            if entry.actualMinutes > 0 { parts.append("\(entry.actualMinutes) min actual") }
            return parts.joined(separator: " · ")
        default:
            if let parentTitle {
                return ["Attached to \(parentTitle)", entry.subject]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
            }
            return entry.subtitle
        }
    }

    private var showsSecondaryRow: Bool {
        entry.kind == .exam || entry.isReview || parentTitle != nil
            || !secondaryText.isEmpty
            || (entry.effectivePriority == .high && !entry.done)
    }

    private var accessibilityHint: String {
        var parts: [String] = []
        if !secondaryText.isEmpty { parts.append(secondaryText) }
        if let reviewSummary { parts.append(reviewSummary) }
        if let attachedSummary { parts.append(attachedSummary) }
        parts.append(contentsOf: entry.activeTags)
        if entry.effectivePriority == .high && !entry.done { parts.append("High priority") }
        if entry.reminder != nil { parts.append("Reminder set") }
        if let rule = entry.repeatRule { parts.append(rule.sentence) }
        if entry.pinnedToDesktop == true { parts.append("Pinned to desktop") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(entry.done ? Color.accentColor : Color.secondary)
                    .frame(width: 28, height: 33)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .buttonStyle(PressFeedback(highlight: true))
            .help(entry.done ? "Reopen" : "Mark complete")
            .accessibilityLabel(entry.done ? "Reopen \(entry.title)" : "Mark \(entry.title) complete")

            Button(action: edit) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(entry.title)
                                .font(.body.weight(.medium))
                                .lineLimit(2)
                                .strikethrough(entry.done)
                            if entry.reminder != nil {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("Reminder set")
                            }
                            if let rule = entry.repeatRule {
                                Image(systemName: "repeat")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .help(rule.sentence)
                                    .accessibilityLabel(rule.sentence)
                            }
                            if entry.pinnedToDesktop == true {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.accentColor)
                                    .help("Pinned to the desktop as a bubble")
                                    .accessibilityLabel("Pinned to desktop")
                            }
                        }
                        if showsSecondaryRow {
                            HStack(spacing: 7) {
                                if entry.kind == .exam {
                                    Text(entry.kind.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color(red: 0.72, green: 0.13, blue: 0.20), in: Capsule())
                                        .fixedSize()
                                } else if entry.isReview {
                                    Text("Review")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color(red: 0.42, green: 0.29, blue: 0.65), in: Capsule())
                                        .fixedSize()
                                } else if parentTitle != nil {
                                    Image(systemName: "paperclip")
                                        .font(.system(size: 9))
                                        .accessibilityLabel("Attached task")
                                }
                                if !secondaryText.isEmpty {
                                    Text(secondaryText).lineLimit(1)
                                }
                                if entry.effectivePriority == .high && !entry.done {
                                    Text(secondaryText.isEmpty ? "High priority" : "·  High priority")
                                        .foregroundStyle(Color.red)
                                        .fixedSize()
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        if !entry.activeTags.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(entry.activeTags, id: \.self) { tag in
                                    TaskTagChip(tag: tag, selected: true)
                                }
                            }
                        }
                        if let reviewSummary {
                            Text(reviewSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let attachedSummary {
                            HStack(spacing: 4) {
                                Image(systemName: "paperclip")
                                    .font(.system(size: 9))
                                Text(attachedSummary)
                                    .lineLimit(1)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 6)
                    if let date = entry.startsOn {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(DateText.dueLabel(date))
                            if let time = DateText.parseTime(entry.time) {
                                Text(time.formatted(.dateTime.hour().minute()))
                            }
                        }
                        .font(.callout)
                        .foregroundStyle(!entry.done && date < DateText.calendar.startOfDay(for: .now)
                                         ? Color.red : Color.secondary)
                    }
                }
                .padding(.vertical, 8)
                .frame(minHeight: 47)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressFeedback(highlight: true))
            .accessibilityLabel("Edit \(entry.title)")
            .accessibilityHint(accessibilityHint)

            if let addAttached {
                quickAction("plus.circle", help: "Add attached task",
                            label: "Add attached task to \(entry.title)", action: addAttached)
            }
            if let scheduleReview {
                quickAction("plus.circle", help: "Schedule review", label: "Schedule review for \(entry.title)",
                            action: scheduleReview)
            }
            if let planToday {
                quickAction("calendar.badge.plus", help: "Plan for today", label: "Plan \(entry.title) for today",
                            showsText: true, action: planToday)
            }
            if let togglePin {
                quickAction(entry.pinnedToDesktop == true ? "pin.fill" : "pin",
                            help: entry.pinnedToDesktop == true
                                ? "Unpin from desktop"
                                : "Pin to desktop",
                            label: entry.pinnedToDesktop == true
                                ? "Unpin \(entry.title) from desktop"
                                : "Pin \(entry.title) to desktop",
                            tinted: entry.pinnedToDesktop == true,
                            action: togglePin)
            }
        }
        .contextMenu {
            Button(entry.done ? "Reopen" : "Mark Complete", action: toggle)
            Button("Edit…", action: edit)
            if let togglePin {
                Divider()
                Button(entry.pinnedToDesktop == true ? "Unpin from Desktop" : "Pin to Desktop",
                       action: togglePin)
                if let pickBubbleColor {
                    Button("Desktop Color…", action: pickBubbleColor)
                }
            }
        }
    }

    private func quickAction(_ symbol: String, help: String, label: String,
                             showsText: Bool = false, tinted: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                if showsText {
                    Text("Plan today")
                        .font(.caption)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(tinted ? Color.accentColor : Color.secondary)
            .padding(.horizontal, showsText ? 8 : 0)
            .frame(minWidth: 28, minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedback(highlight: true))
        .help(help)
        .accessibilityLabel(label)
    }
}

struct MonthGrid: View {
    @Binding var month: Date
    @Binding var selection: Date
    let eventDays: Set<String>

    private var calendar: Calendar { DateText.calendar }
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4), count: 7) }
    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }
    private var days: [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        let cellCount = ((count + leading + 6) / 7) * 7
        return (0..<cellCount).compactMap { calendar.date(byAdding: .day, value: $0 - leading, to: interval.start) }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button("Today") { selection = .now; month = selection }
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous month")
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next month")
            }
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(weekdays.indices, id: \.self) { index in
                    Text(weekdays[index])
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                ForEach(days, id: \.self) { date in
                    dayButton(date)
                }
            }
        }
    }

    private func dayButton(_ date: Date) -> some View {
        let selected = calendar.isDate(date, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(date)
        let belongs = calendar.isDate(date, equalTo: month, toGranularity: .month)
        let hasEntries = eventDays.contains(DateText.day(date))
        return Button {
            selection = date
            if !belongs { month = date }
        } label: {
            VStack(spacing: 2) {
                Text(date.formatted(.dateTime.day()))
                    .font(.system(.body, design: .monospaced).weight(isToday ? .semibold : .regular))
                Circle()
                    .fill(hasEntries ? (selected ? Color.white : Color.accentColor) : .clear)
                    .frame(width: 4, height: 4)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(selected ? Color.accentColor : isToday ? Color.accentColor.opacity(0.12) : .clear,
                        in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(selected ? Color.white : belongs ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + (hasEntries ? ", has entries" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func move(_ direction: Int) {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let newMonth = calendar.date(byAdding: .month, value: direction, to: start) else { return }
        month = newMonth
        selection = newMonth
    }
}
