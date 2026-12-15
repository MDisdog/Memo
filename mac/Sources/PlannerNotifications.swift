import AppKit
import Foundation
import UserNotifications

/// Owns the macOS notification permission and keeps scheduled reminders in sync
/// with the planner. Reminders are individual calendar triggers, so macOS can
/// deliver them even when Memo is not running.
@MainActor
final class PlannerNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var status: UNAuthorizationStatus = .notDetermined

    private let center = UNUserNotificationCenter.current()
    private let identifierPrefix = "memo.reminder."

    override init() {
        super.init()
        center.delegate = self
    }

    /// Refresh the permission without showing a system prompt.
    func start() async {
        await refreshStatus()
    }

    /// Ask for permission the first time a reminder is saved.
    func requestAuthorization() async {
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        await refreshStatus()
    }

    func refreshStatus() async {
        let settings = await center.notificationSettings()
        status = settings.authorizationStatus
    }

    func sync(with entries: [Entry]) async {
        await refreshStatus()
        guard status == .authorized || status == .provisional else { return }

        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)

        let now = Date()
        for entry in entries where !entry.done {
            guard let fireDate = entry.reminderDate, fireDate > now else { continue }
            let components = DateText.calendar
                .dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let content = UNMutableNotificationContent()
            content.title = entry.title
            content.body = body(for: entry)
            content.sound = .default
            content.threadIdentifier = "memo.reminders"
            content.userInfo = ["entryID": entry.id]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: identifierPrefix + entry.id,
                                                content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    func openSystemSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }

    private func body(for entry: Entry) -> String {
        var parts: [String] = []
        let type = entry.kind == .exam ? "Exam" : entry.typeName.isEmpty ? entry.kind.title : entry.typeName
        parts.append(type)
        if !entry.subject.isEmpty { parts.append(entry.subject) }
        if let day = entry.startsOn {
            if let time = DateText.parseTime(entry.time) {
                parts.append("\(DateText.dueLabel(day)) at \(time.formatted(.dateTime.hour().minute()))")
            } else {
                parts.append(DateText.dueLabel(day))
            }
        }
        return parts.joined(separator: " · ")
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
