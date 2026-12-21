import Foundation
import SwiftUI

enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case task, exam, study, memo

    static let builtInTypes: [Self] = [.task, .exam, .study]

    var id: Self { self }

    var title: String {
        switch self {
        case .task: "Task"
        case .exam: "Exam"
        case .study: "Study session"
        case .memo: "Memo"
        }
    }

    var icon: String {
        switch self {
        case .task: "checklist"
        case .exam: "doc.text"
        case .study: "book"
        case .memo: "note.text"
        }
    }

    var supportsTaskDetails: Bool { self == .task || self == .memo }
    var supportsTags: Bool { self != .study }
    var supportsReminders: Bool { self != .study }
    var supportsPriority: Bool { self != .study }
    var supportsRepeat: Bool { self != .study }
    var dateLabel: String { supportsTaskDetails ? "Due date" : "Date" }

    static func builtInType(named name: String) -> Self? {
        if name.caseInsensitiveCompare("Study") == .orderedSame { return .study }
        return builtInTypes.first { $0.title.caseInsensitiveCompare(name) == .orderedSame }
    }
}

enum EntryPriority: String, Codable, CaseIterable, Identifiable {
    case normal = "Normal"
    case high = "High"

    var id: Self { self }
}

enum TaskTag: String, Codable, CaseIterable, Identifiable {
    case summative = "Summative"
    case formative = "Formative"
    case homework = "Homework"
    case project = "Project"

    var id: Self { self }

    static var builtInNames: [String] { allCases.map(\.rawValue) }

    static func canonical(_ name: String) -> String? {
        allCases.first { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }?.rawValue
    }
}

/// How often an entry comes back after it is completed.
enum RepeatUnit: String, Codable, CaseIterable, Identifiable {
    case day, week, month, year

    var id: Self { self }

    var singular: String {
        switch self {
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .year: "year"
        }
    }

    var plural: String { singular + "s" }

    var calendarComponent: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}

struct RepeatRule: Codable, Equatable {
    var unit: RepeatUnit
    var interval: Int

    init(unit: RepeatUnit = .week, interval: Int = 1) {
        self.unit = unit
        self.interval = min(max(interval, 1), 99)
    }

    private enum CodingKeys: String, CodingKey { case unit, interval }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        unit = try container.decodeIfPresent(RepeatUnit.self, forKey: .unit) ?? .week
        let raw = try container.decodeIfPresent(Int.self, forKey: .interval) ?? 1
        interval = min(max(raw, 1), 99)
    }

    var summary: String {
        switch (unit, interval) {
        case (.day, 1): "Daily"
        case (.week, 1): "Weekly"
        case (.month, 1): "Monthly"
        case (.year, 1): "Yearly"
        default: "Every \(interval) \(unit.plural)"
        }
    }

    var sentence: String {
        switch (unit, interval) {
        case (.day, 1): "Repeats daily"
        case (.week, 1): "Repeats weekly"
        case (.month, 1): "Repeats monthly"
        case (.year, 1): "Repeats yearly"
        default: "Repeats every \(interval) \(unit.plural)"
        }
    }

    /// The next date after `day`, skipping occurrences that are already in the past.
    func nextDate(after day: Date, today: Date = .now) -> Date? {
        let calendar = DateText.calendar
        let floor = calendar.startOfDay(for: today)
        guard var next = calendar.date(byAdding: unit.calendarComponent, value: interval, to: day) else {
            return nil
        }
        var guardCount = 0
        while next <= floor && guardCount < 400 {
            guard let later = calendar.date(byAdding: unit.calendarComponent, value: interval, to: next) else {
                return nil
            }
            next = later
            guardCount += 1
        }
        return next
    }
}

enum ReminderMode: String, Codable, CaseIterable, Identifiable {
    case dayBefore, atDueTime, custom

    var id: Self { self }

    var title: String {
        switch self {
        case .dayBefore: "1 day before"
        case .atDueTime: "At due time"
        case .custom: "Custom time"
        }
    }

    var shortTitle: String {
        switch self {
        case .dayBefore: "Day before"
        case .atDueTime: "At due"
        case .custom: "Custom"
        }
    }
}

/// A reminder preference stored on the entry. Custom reminders keep their own
/// date and time so they can land at a convenient hour, separate from the due date.
struct Reminder: Codable, Equatable {
    var mode: ReminderMode
    var customDate: String
    var customTime: String

    init(mode: ReminderMode = .dayBefore, customDate: String = "", customTime: String = "") {
        self.mode = mode
        self.customDate = customDate
        self.customTime = customTime
    }

    private enum CodingKeys: String, CodingKey {
        case mode, customDate, customTime
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decodeIfPresent(ReminderMode.self, forKey: .mode) ?? .dayBefore
        customDate = try container.decodeIfPresent(String.self, forKey: .customDate) ?? ""
        customTime = try container.decodeIfPresent(String.self, forKey: .customTime) ?? ""
    }
}

struct Entry: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title = ""
    var kind: EntryKind = .task
    var subject = ""
    var date = ""
    var time = ""
    var minutes = 0
    var priority: EntryPriority = .normal
    var notes = ""
    var done = false
    var sample = false
    var tags: [String]?
    var customType: String?
    var reminder: Reminder?
    /// Study sessions can point at the exam they prepare for.
    var examID: String?
    /// A task can hang off another task while remaining a separate planner entry.
    var parentID: String?
    /// Time actually spent, as opposed to the planned `minutes`.
    var actualMinutes = 0
    /// When set, completing the entry records it and schedules the next occurrence.
    var repeatRule: RepeatRule?
    /// 1.9: the entry is pinned to the desktop as a floating bubble.
    /// Optional so planner files written by 1.4–1.8 keep loading unchanged.
    var pinnedToDesktop: Bool?
    /// 1.9: per-bubble colour override, `#RRGGBB`. `nil` uses the global colour.
    var bubbleColorHex: String?
    /// Set when a pinned task is completed in Bubbles mode with Wooden Stick enabled,
    /// keeping its bubble on the desktop with a red dot until pierced.
    var pendingBubblePop: Bool?
    /// Optional Star Mode celestial body override (`CelestialBodyType.rawValue`). `nil` = Auto.
    var celestialType: String?

    init(id: String = UUID().uuidString, title: String = "", kind: EntryKind = .task,
         subject: String = "", date: String = "", time: String = "", minutes: Int = 0,
         priority: EntryPriority = .normal, notes: String = "", done: Bool = false,
         sample: Bool = false, tags: [String]? = nil, customType: String? = nil,
         reminder: Reminder? = nil, examID: String? = nil, parentID: String? = nil,
         actualMinutes: Int = 0, repeatRule: RepeatRule? = nil,
         pinnedToDesktop: Bool? = nil, bubbleColorHex: String? = nil,
         pendingBubblePop: Bool? = nil, celestialType: String? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.subject = subject
        self.date = date
        self.time = time
        self.minutes = minutes
        self.priority = priority
        self.notes = notes
        self.done = done
        self.sample = sample
        self.tags = tags
        self.customType = customType
        self.reminder = reminder
        self.examID = examID
        self.parentID = parentID
        self.actualMinutes = actualMinutes
        self.repeatRule = repeatRule
        self.pinnedToDesktop = pinnedToDesktop
        self.bubbleColorHex = bubbleColorHex
        self.pendingBubblePop = pendingBubblePop
        self.celestialType = celestialType
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, kind, subject, date, time, minutes, priority, notes, done, sample
        case tags, customType, reminder, examID, parentID, actualMinutes, repeatRule
        case pinnedToDesktop, bubbleColorHex, pendingBubblePop, celestialType
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        kind = try container.decodeIfPresent(EntryKind.self, forKey: .kind) ?? .task
        subject = try container.decodeIfPresent(String.self, forKey: .subject) ?? ""
        date = try container.decodeIfPresent(String.self, forKey: .date) ?? ""
        time = try container.decodeIfPresent(String.self, forKey: .time) ?? ""
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        priority = try container.decodeIfPresent(EntryPriority.self, forKey: .priority) ?? .normal
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        done = try container.decodeIfPresent(Bool.self, forKey: .done) ?? false
        sample = try container.decodeIfPresent(Bool.self, forKey: .sample) ?? false
        tags = try container.decodeIfPresent([String].self, forKey: .tags)
        customType = try container.decodeIfPresent(String.self, forKey: .customType)
        reminder = try container.decodeIfPresent(Reminder.self, forKey: .reminder)
        examID = try container.decodeIfPresent(String.self, forKey: .examID)
        parentID = try container.decodeIfPresent(String.self, forKey: .parentID)
        actualMinutes = try container.decodeIfPresent(Int.self, forKey: .actualMinutes) ?? 0
        repeatRule = try container.decodeIfPresent(RepeatRule.self, forKey: .repeatRule)
        pinnedToDesktop = try container.decodeIfPresent(Bool.self, forKey: .pinnedToDesktop)
        bubbleColorHex = try container.decodeIfPresent(String.self, forKey: .bubbleColorHex)
        pendingBubblePop = try container.decodeIfPresent(Bool.self, forKey: .pendingBubblePop)
        celestialType = try container.decodeIfPresent(String.self, forKey: .celestialType)
    }

    var startsOn: Date? { DateText.parseDay(date) }
    var typeName: String { kind == .memo ? customType ?? "" : kind.title }

    /// Whether this entry should currently appear as a desktop bubble.
    var isPinnedToDesktop: Bool { pinnedToDesktop == true && !done }

    /// Whether this completed pinned entry is waiting on the desktop to be pierced by the wooden stick.
    var isPendingBubblePop: Bool { pinnedToDesktop == true && done && pendingBubblePop == true }

    /// Explicit Star Mode celestial body override, or `nil` when Auto.
    var resolvedCelestialOverride: CelestialBodyType? {
        celestialType.flatMap(CelestialBodyType.init(rawValue:))
    }

    /// Resolved `#RRGGBB` tint for a desktop bubble: per-entry override when valid,
    /// otherwise the global default tint.
    func bubbleHex(fallback: String) -> String {
        BubbleColor.normalize(bubbleColorHex) ?? BubbleColor.normalize(fallback) ?? BubbleColor.defaultHex
    }
    /// Tag names as stored, normalised for display: built-ins first in their
    /// canonical order, then custom tags alphabetically. Matching is
    /// case-insensitive so hand-edited files and imports stay tidy.
    var activeTags: [String] {
        guard kind.supportsTags, let tags else { return [] }
        let names = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var result: [String] = []
        for builtIn in TaskTag.builtInNames
        where names.contains(where: { $0.caseInsensitiveCompare(builtIn) == .orderedSame }) {
            result.append(builtIn)
        }
        let customs = names
            .filter { TaskTag.canonical($0) == nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        for name in customs
        where !result.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            result.append(name)
        }
        return result
    }

    func hasTag(_ name: String) -> Bool {
        activeTags.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    var effectivePriority: EntryPriority {
        hasTag(TaskTag.summative.rawValue) ? .high : priority
    }
    var isReview: Bool { kind == .study && examID != nil }

    /// Moment at which macOS should fire this entry's reminder, if any.
    var reminderDate: Date? {
        guard kind.supportsReminders, let reminder, let day = startsOn else { return nil }
        switch reminder.mode {
        case .custom:
            guard let customDay = DateText.parseDay(reminder.customDate) else { return nil }
            let customTime = DateText.parseTime(reminder.customTime) ?? DateText.defaultTime
            return DateText.combine(day: customDay, time: customTime)
        case .dayBefore, .atDueTime:
            let dueTime = DateText.parseTime(time) ?? DateText.defaultTime
            guard let due = DateText.combine(day: day, time: dueTime) else { return nil }
            return DateText.calendar.date(byAdding: .day, value: reminder.mode == .dayBefore ? -1 : 0, to: due)
        }
    }

    var subtitle: String {
        var parts = [subject, typeName].filter { !$0.isEmpty }
        if kind == .study && minutes > 0 { parts.append("\(minutes) min planned") }
        if kind == .study && actualMinutes > 0 { parts.append("\(actualMinutes) min actual") }
        return parts.joined(separator: " · ")
    }

    func matches(_ search: String) -> Bool {
        let terms = [title, subject, notes, typeName] + activeTags
        return search.isEmpty || terms.contains { $0.localizedStandardContains(search) }
    }
}

struct ReviewSummary {
    let count: Int
    let doneCount: Int
    let plannedMinutes: Int
    let actualMinutes: Int

    init(reviews: [Entry]) {
        count = reviews.count
        doneCount = reviews.filter(\.done).count
        plannedMinutes = reviews.reduce(0) { $0 + $1.minutes }
        actualMinutes = reviews.reduce(0) { $0 + $1.actualMinutes }
    }

    var text: String {
        let reviewWord = count == 1 ? "review" : "reviews"
        return "\(count) \(reviewWord) · \(plannedMinutes) min planned · \(actualMinutes) min actual"
    }
}

struct PlannerFile: Codable {
    var entries: [Entry] = []
}

enum DateText {
    static var calendar: Calendar { .autoupdatingCurrent }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = format
        return formatter
    }

    static let dayFormatter = formatter("yyyy-MM-dd")
    static let timeFormatter = formatter("HH:mm")
    static let backupFormatter = formatter("yyyyMMdd-HHmmss-SSS")

    static let defaultTime: Date = timeFormatter.date(from: "09:00") ?? .now

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func parseDay(_ key: String) -> Date? { dayFormatter.date(from: key) }
    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func parseTime(_ key: String) -> Date? { timeFormatter.date(from: key) }

    static func combine(day: Date, time: Date) -> Date? {
        let calendar = calendar
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        let clock = calendar.dateComponents([.hour, .minute], from: time)
        components.hour = clock.hour
        components.minute = clock.minute
        components.second = 0
        return calendar.date(from: components)
    }

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func weekInterval(containing date: Date) -> DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 7 * 86_400)
    }

    static func dueLabel(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let nowYear = calendar.component(.year, from: .now)
        if calendar.component(.year, from: date) != nowYear {
            return date.formatted(.dateTime.month(.abbreviated).day().year())
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct PendingUndo: Identifiable, Equatable {
    let id = UUID()
    let title: String
}

struct BackupVersion: Identifiable, Hashable {
    let url: URL
    let createdAt: Date
    let entryCount: Int

    var id: URL { url }
}

@MainActor
final class PlannerStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published var message: String?
    @Published var pendingUndo: PendingUndo?
    @Published var isShowingVersions = false
    @Published private(set) var backupVersions: [BackupVersion] = []

    let storageURL: URL
    let backupsURL: URL
    let notifications: PlannerNotifications?
    /// Predicate queried when completing a pinned task to decide whether it stays
    /// as a red-dot "ready to pierce" desktop bubble until stabbed by the wooden stick.
    var shouldMarkCompletedPinnedForPop: () -> Bool = { true }
    private var canWrite = true
    private var undoStack: [UndoSnapshot] = []
    private var redoStack: [UndoSnapshot] = []
    private weak var boundUndoManager: UndoManager?
    private var isApplyingUndoManagerAction = false
    private var undoBannerTask: Task<Void, Never>?

    static let starterSubjects = ["Mathematics", "Biology", "Chemistry", "Economics", "English", "Physics", "Personal"]
    static let backupLimit = 30
    static let undoLimit = 25

    private struct UndoSnapshot {
        let label: String
        let entries: [Entry]
    }

    init(storageURL: URL? = nil, notifications: PlannerNotifications? = nil) {
        self.storageURL = storageURL ?? URL.applicationSupportDirectory
            .appending(path: "Memo", directoryHint: .isDirectory)
            .appending(path: "Planner.json")
        self.backupsURL = self.storageURL.deletingLastPathComponent()
            .appending(path: "Backups", directoryHint: .isDirectory)
        self.notifications = notifications
        do {
            let file = try Self.decode(Data(contentsOf: self.storageURL))
            entries = file.entries
        } catch let error as NSError where error.domain == NSCocoaErrorDomain
            && error.code == NSFileReadNoSuchFileError {
            entries = []
        } catch {
            canWrite = false
            message = "Memo couldn’t read your saved planner. The file was preserved at \(self.storageURL.path)."
        }
    }

    var subjects: [String] {
        var subjects = Self.starterSubjects
        for name in entries.map(\.subject) where !name.isEmpty
            && !subjects.contains(where: { $0.compare(name, options: .caseInsensitive) == .orderedSame }) {
            subjects.append(name)
        }
        return subjects.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Custom tags collected from the entries, so the editor and filters can
    /// offer tags that were typed once even after the original entry is gone.
    var customTags: [String] {
        var names: [String] = []
        for entry in entries {
            for name in entry.activeTags where TaskTag.canonical(name) == nil
                && !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                names.append(name)
            }
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var allTags: [String] { TaskTag.builtInNames + customTags }

    var customTypes: [String] {
        var names = [String]()
        for name in entries.filter({ $0.kind == .memo }).compactMap(\.customType) where !name.isEmpty
            && !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            names.append(name)
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var examEntries: [Entry] {
        entries.filter { $0.kind == .exam }.sorted { a, b in
            let aDate = a.date.isEmpty ? "~" : a.date
            let bDate = b.date.isEmpty ? "~" : b.date
            if aDate != bDate { return aDate < bDate }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var undoLabel: String? { undoStack.last?.label }
    var canRedo: Bool { !redoStack.isEmpty }
    var redoLabel: String? { redoStack.last?.label }
    var remindersDenied: Bool { notifications?.status == .denied }

    func attachUndoManager(_ undoManager: UndoManager?) {
        guard boundUndoManager !== undoManager else { return }
        boundUndoManager?.removeAllActions(withTarget: self)
        boundUndoManager = undoManager
        guard let undoManager else { return }
        undoManager.levelsOfUndo = Self.undoLimit
        guard !undoStack.isEmpty else { return }
        let wasGroupingByEvent = undoManager.groupsByEvent
        undoManager.groupsByEvent = false
        for snapshot in undoStack {
            undoManager.beginUndoGrouping()
            registerUndoAction(label: snapshot.label)
            undoManager.endUndoGrouping()
        }
        undoManager.groupsByEvent = wasGroupingByEvent
    }

    func reviewSummary(for exam: Entry) -> ReviewSummary {
        ReviewSummary(reviews: entries.filter { $0.kind == .study && $0.examID == exam.id })
    }

    func examTitle(for review: Entry) -> String? {
        guard let examID = review.examID else { return nil }
        return entries.first { $0.id == examID && $0.kind == .exam }?.title
    }

    func parentTitle(for entry: Entry) -> String? {
        guard let parentID = entry.parentID else { return nil }
        return entries.first { $0.id == parentID && $0.kind.supportsTaskDetails }?.title
    }

    func attachedEntries(for entry: Entry) -> [Entry] {
        entries.filter { $0.parentID == entry.id }
    }

    func attachedSummary(for entry: Entry) -> String? {
        let attached = attachedEntries(for: entry)
        guard !attached.isEmpty else { return nil }
        let done = attached.filter(\.done).count
        return "\(attached.count) attached \(attached.count == 1 ? "task" : "tasks") · \(done) done"
    }

    /// Task-like entries this entry can be attached to without creating a cycle.
    func parentCandidates(for entry: Entry) -> [Entry] {
        var excluded: Set<String> = [entry.id]
        var foundDescendant = true
        while foundDescendant {
            foundDescendant = false
            for candidate in entries where !excluded.contains(candidate.id) {
                if let parentID = candidate.parentID, excluded.contains(parentID) {
                    excluded.insert(candidate.id)
                    foundDescendant = true
                }
            }
        }
        return entries.filter { $0.kind.supportsTaskDetails && !excluded.contains($0.id) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func prepareReminders() async {
        guard let notifications else { return }
        await notifications.start()
        if notifications.status == .notDetermined,
           entries.contains(where: { !$0.done && $0.reminder != nil }) {
            await notifications.requestAuthorization()
        }
        await notifications.sync(with: entries)
        objectWillChange.send()
    }

    func refreshReminders() {
        guard let notifications else { return }
        let snapshot = entries
        Task {
            await notifications.sync(with: snapshot)
            objectWillChange.send()
        }
    }

    func openNotificationSettings() {
        notifications?.openSystemSettings()
    }

    private func syncReminders() {
        guard let notifications else { return }
        let snapshot = entries
        Task { await notifications.sync(with: snapshot) }
    }

    private func requestNotificationAccessIfNeeded() {
        guard let notifications, notifications.status == .notDetermined,
              entries.contains(where: { !$0.done && $0.reminder != nil }) else { return }
        Task {
            await notifications.requestAuthorization()
            await notifications.sync(with: entries)
            objectWillChange.send()
        }
    }

    @discardableResult
    private func commit(_ updated: [Entry], undoLabel: String? = nil, makeBackup: Bool = true) -> Bool {
        guard canWrite else {
            message = "Memo couldn’t open its saved planner. Your original file was preserved at \(storageURL.path)."
            return false
        }
        let previous = entries
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if makeBackup {
                backupCurrentPlanner()
            }
            try Self.encode(updated).write(to: storageURL, options: .atomic)
            if let undoLabel {
                undoStack.append(UndoSnapshot(label: undoLabel, entries: previous))
                if undoStack.count > Self.undoLimit {
                    undoStack.removeFirst(undoStack.count - Self.undoLimit)
                }
                redoStack.removeAll()
                if !isApplyingUndoManagerAction {
                    registerUndoAction(label: undoLabel)
                }
            }
            entries = updated
            syncReminders()
            requestNotificationAccessIfNeeded()
            return true
        } catch {
            message = "Memo couldn’t save your changes. \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func save(_ entry: Entry, replacing existingID: String?, undoLabel: String? = nil) -> Bool {
        var updated = entries
        let label: String
        if let existingID, let index = updated.firstIndex(where: { $0.id == existingID }) {
            updated[index] = entry
            label = undoLabel ?? "Edit “\(entry.title)”"
        } else {
            updated.append(entry)
            label = undoLabel ?? "New “\(entry.title)”"
        }
        return commit(updated, undoLabel: label)
    }

    func toggle(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        if !entry.done, let rule = entry.repeatRule, let due = entry.startsOn,
           let next = rule.nextDate(after: due) {
            completeRepeating(entry, next: next)
            return
        }
        var toggled = entry
        toggled.done.toggle()
        if toggled.done {
            toggled.pendingBubblePop = (entry.pinnedToDesktop == true && shouldMarkCompletedPinnedForPop()) ? true : nil
        } else {
            toggled.pendingBubblePop = nil
        }
        _ = save(toggled, replacing: id)
    }

    /// Completing a repeating entry keeps it in Completed and creates the next
    /// occurrence as a fresh open entry, so history is not lost.
    private func completeRepeating(_ entry: Entry, next: Date) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        var updated = entries
        var finished = entry
        finished.done = true
        finished.repeatRule = nil
        finished.pendingBubblePop = (entry.pinnedToDesktop == true && shouldMarkCompletedPinnedForPop()) ? true : nil
        var upcoming = entry
        upcoming.id = UUID().uuidString
        upcoming.done = false
        upcoming.date = DateText.day(next)
        upcoming.pendingBubblePop = nil
        updated[index] = finished
        updated.append(upcoming)
        _ = commit(updated, undoLabel: "Complete “\(entry.title)”")
    }

    func planForToday(_ id: String) {
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        entry.date = DateText.day(.now)
        _ = save(entry, replacing: id)
    }

    /// Pins an open entry to the desktop or unpins it. Routed through `commit` so
    /// ⌘Z restores the previous pin state.
    func togglePin(_ id: String) {
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        let pinned = entry.pinnedToDesktop == true
        entry.pinnedToDesktop = pinned ? nil : true
        if pinned {
            entry.pendingBubblePop = nil
        }
        _ = save(entry, replacing: id,
                 undoLabel: pinned ? "Unpin “\(entry.title)”" : "Pin “\(entry.title)”")
    }

    /// Clears the completed-bubble pop flag after the user pierces or dismisses it.
    func dismissPoppedBubble(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }),
              entries[index].pendingBubblePop == true else { return }
        var updated = entries
        updated[index].pendingBubblePop = nil
        _ = commit(updated, undoLabel: nil, makeBackup: false)
    }

    /// Sets or clears the Star Mode celestial body override.
    func setCelestialType(_ id: String, type: CelestialBodyType?) {
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        let nextRaw = type?.rawValue
        guard entry.celestialType != nextRaw else { return }
        entry.celestialType = nextRaw
        _ = save(entry, replacing: id, undoLabel: "Change celestial body of “\(entry.title)”")
    }

    /// Sets or clears the per-bubble colour override. Strings that are not a
    /// six-digit hex colour are ignored so a typo can never corrupt the planner.
    func setBubbleColor(_ id: String, hex: String?) {
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        let normalized = BubbleColor.normalize(hex)
        if hex != nil, normalized == nil { return }
        guard entry.bubbleColorHex != normalized else { return }
        entry.bubbleColorHex = normalized
        _ = save(entry, replacing: id, undoLabel: "Change bubble colour of “\(entry.title)”")
    }

    /// Updates an entry's notes inline (e.g., from a desktop sticky note) with undo support.
    func updateNotes(_ id: String, notes: String) {
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard entry.notes != trimmed else { return }
        entry.notes = trimmed
        _ = save(entry, replacing: id, undoLabel: "Edit notes of “\(entry.title)”")
    }

    /// The entries that should have a desktop bubble right now.
    var pinnedEntries: [Entry] {
        entries.filter { $0.isPinnedToDesktop }
    }

    /// Completed pinned entries waiting on the desktop with a red dot to be stabbed.
    var pendingPopEntries: [Entry] {
        entries.filter(\.isPendingBubblePop)
    }

    /// All desktop bubbles currently visible in Bubbles mode (open pinned + pending pop).
    var desktopBubbleEntries: [Entry] {
        entries.filter { $0.isPinnedToDesktop || $0.isPendingBubblePop }
    }

    func delete(_ id: String) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }) else { return false }
        var updated = entries.filter { $0.id != id }
        if entry.kind == .exam {
            for index in updated.indices where updated[index].kind == .study && updated[index].examID == id {
                updated[index].examID = nil
            }
        }
        for index in updated.indices where updated[index].parentID == id {
            updated[index].parentID = nil
        }
        guard commit(updated, undoLabel: "Delete “\(entry.title)”") else { return false }
        showUndoBanner(for: entry.title)
        return true
    }

    func undo() {
        if let um = boundUndoManager, !isApplyingUndoManagerAction, um.canUndo {
            um.undo()
            return
        }
        applyUndoSnapshot(registerRedoInManager: false)
    }

    func redo() {
        if let um = boundUndoManager, !isApplyingUndoManagerAction, um.canRedo {
            um.redo()
            return
        }
        applyRedoSnapshot(registerUndoInManager: false)
    }

    private func registerUndoAction(label: String) {
        guard let um = boundUndoManager else { return }
        um.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                store.performUndoFromManager()
            }
        }
        um.setActionName(label)
    }

    private func registerRedoAction(label: String) {
        guard let um = boundUndoManager else { return }
        um.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                store.performRedoFromManager()
            }
        }
        um.setActionName(label)
    }

    private func performUndoFromManager() {
        isApplyingUndoManagerAction = true
        defer { isApplyingUndoManagerAction = false }
        applyUndoSnapshot(registerRedoInManager: true)
    }

    private func performRedoFromManager() {
        isApplyingUndoManagerAction = true
        defer { isApplyingUndoManagerAction = false }
        applyRedoSnapshot(registerUndoInManager: true)
    }

    private func applyUndoSnapshot(registerRedoInManager: Bool) {
        guard let snapshot = undoStack.popLast() else { return }
        let current = entries
        undoBannerTask?.cancel()
        pendingUndo = nil
        if commit(snapshot.entries, makeBackup: true) {
            redoStack.append(UndoSnapshot(label: snapshot.label, entries: current))
            if redoStack.count > Self.undoLimit {
                redoStack.removeFirst(redoStack.count - Self.undoLimit)
            }
            if registerRedoInManager {
                registerRedoAction(label: snapshot.label)
            }
        } else {
            undoStack.append(snapshot)
        }
    }

    private func applyRedoSnapshot(registerUndoInManager: Bool) {
        guard let snapshot = redoStack.popLast() else { return }
        let current = entries
        undoBannerTask?.cancel()
        pendingUndo = nil
        if commit(snapshot.entries, makeBackup: true) {
            undoStack.append(UndoSnapshot(label: snapshot.label, entries: current))
            if undoStack.count > Self.undoLimit {
                undoStack.removeFirst(undoStack.count - Self.undoLimit)
            }
            if registerUndoInManager {
                registerUndoAction(label: snapshot.label)
            }
        } else {
            redoStack.append(snapshot)
        }
    }

    func dismissUndoBanner() {
        undoBannerTask?.cancel()
        pendingUndo = nil
    }

    private func showUndoBanner(for title: String) {
        undoBannerTask?.cancel()
        let pending = PendingUndo(title: title)
        pendingUndo = pending
        undoBannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(9))
            guard !Task.isCancelled, let self, self.pendingUndo?.id == pending.id else { return }
            self.pendingUndo = nil
        }
    }

    func presentVersions() {
        refreshBackupVersions()
        isShowingVersions = true
    }

    func refreshBackupVersions() {
        backupVersions = Self.loadBackups(at: backupsURL)
    }

    func restore(_ version: BackupVersion) {
        do {
            let restored = try Self.decode(Data(contentsOf: version.url)).entries
            if commit(restored, undoLabel: "Restore version") {
                refreshBackupVersions()
                message = "Restored \(version.entryCount) \(version.entryCount == 1 ? "entry" : "entries") from \(version.createdAt.formatted(date: .abbreviated, time: .shortened)). Use Undo if this wasn’t intended."
            }
        } catch {
            message = "Memo couldn’t restore this backup. \(error.localizedDescription)"
        }
    }

    func export(to url: URL) {
        do {
            try Self.encode(entries).write(to: url, options: .atomic)
        } catch {
            message = "Memo couldn’t export the planner. \(error.localizedDescription)"
        }
    }

    func importEntries(from url: URL) {
        do {
            let incoming = try Self.decode(Data(contentsOf: url)).entries
            var updated = entries
            var knownIDs = Set(entries.map(\.id))
            for entry in incoming where !entry.sample && knownIDs.insert(entry.id).inserted {
                updated.append(entry)
            }
            let added = updated.count - entries.count
            if added == 0 {
                message = "This file has no new entries to add."
            } else if commit(updated, undoLabel: "Import entries") {
                message = "Imported \(added) \(added == 1 ? "entry" : "entries")."
            }
        } catch {
            message = "Memo couldn’t read this file. Choose a JSON export from Memo."
        }
    }

    private func backupCurrentPlanner() {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: storageURL.path) else { return }
        do {
            try fileManager.createDirectory(at: backupsURL, withIntermediateDirectories: true)
            var destination = backupsURL.appending(path: "Planner-\(DateText.backupFormatter.string(from: .now)).json")
            var duplicate = 1
            while fileManager.fileExists(atPath: destination.path) {
                destination = backupsURL.appending(path: "Planner-\(DateText.backupFormatter.string(from: .now))-\(duplicate).json")
                duplicate += 1
            }
            try fileManager.copyItem(at: storageURL, to: destination)
            try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
            pruneBackups()
        } catch {
            // A failed backup must never block saving the planner itself.
        }
    }

    private func pruneBackups() {
        let fileManager = FileManager.default
        let folder = backupsURL
        guard let files = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else { return }
        let plannerFiles = files.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for file in plannerFiles.dropFirst(Self.backupLimit) {
            try? fileManager.removeItem(at: file)
        }
    }

    static func loadBackups(at folder: URL) -> [BackupVersion] {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else { return [] }
        return files.filter { $0.pathExtension == "json" }.compactMap { file -> BackupVersion? in
            guard let data = try? Data(contentsOf: file),
                  let planner = try? decode(data) else { return nil }
            let created = backupDate(for: file) ?? .distantPast
            return BackupVersion(url: file, createdAt: created, entryCount: planner.entries.count)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    private static func backupDate(for file: URL) -> Date? {
        var name = file.deletingPathExtension().lastPathComponent
        if name.hasPrefix("Planner-") { name.removeFirst("Planner-".count) }
        if let date = DateText.backupFormatter.date(from: name) { return date }
        if let dash = name.lastIndex(of: "-"), dash > name.startIndex,
           let date = DateText.backupFormatter.date(from: String(name[..<dash])) { return date }
        return (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private static func encode(_ entries: [Entry]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(PlannerFile(entries: entries))
    }

    private static func decode(_ data: Data) throws -> PlannerFile {
        let file = try JSONDecoder().decode(PlannerFile.self, from: data)
        let ids = Set(file.entries.map(\.id))
        guard ids.count == file.entries.count,
              file.entries.allSatisfy(isValid),
              hasValidParentGraph(file.entries) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return file
    }

    private static func hasValidParentGraph(_ entries: [Entry]) -> Bool {
        let parents = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            entry.parentID.map { (entry.id, $0) }
        })
        for entry in entries {
            var seen: Set<String> = [entry.id]
            var current = entry.parentID
            while let parentID = current, !parentID.isEmpty {
                guard !seen.contains(parentID) else { return false }
                seen.insert(parentID)
                current = parents[parentID]
            }
        }
        return true
    }

    private static func isValid(_ entry: Entry) -> Bool {
        guard !entry.id.isEmpty,
              !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (0...1440).contains(entry.minutes),
              (0...1440).contains(entry.actualMinutes)
        else { return false }
        if let parentID = entry.parentID,
           parentID.isEmpty || parentID == entry.id { return false }
        if !entry.date.isEmpty,
           DateText.parseDay(entry.date).map(DateText.day) != entry.date { return false }
        if !entry.time.isEmpty {
            guard !entry.date.isEmpty,
                  DateText.parseTime(entry.time).map(DateText.time) == entry.time else { return false }
        }
        if let examID = entry.examID,
           entry.kind != .study || examID.isEmpty { return false }
        if let tags = entry.tags {
            guard tags.count <= 20 else { return false }
            var seen: Set<String> = []
            for tag in tags {
                let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.count <= 40, tag == trimmed,
                      seen.insert(trimmed.lowercased()).inserted else { return false }
            }
        }
        if let repeatRule = entry.repeatRule {
            guard entry.kind.supportsRepeat, !entry.date.isEmpty,
                  (1...99).contains(repeatRule.interval) else { return false }
        }
        if !BubbleColor.isValidStored(entry.bubbleColorHex) { return false }
        if !CelestialBodyType.isValidStored(entry.celestialType) { return false }
        if let reminder = entry.reminder {
            guard entry.kind.supportsReminders else { return false }
            if reminder.mode == .custom {
                guard DateText.parseDay(reminder.customDate).map(DateText.day) == reminder.customDate,
                      DateText.parseTime(reminder.customTime).map(DateText.time) == reminder.customTime
                else { return false }
            }
        }
        return true
    }
}
