import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum MemoAppNotification {
    static let newEntry = Notification.Name("MemoAppNotification.newEntry")
    static let selectSection = Notification.Name("MemoAppNotification.selectSection")
}

// MARK: - App Delegate (Keeps Desktop Bubbles Alive After Main Window Closes)

final class MemoAppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var onDidFinishLaunching: (() -> Void)?
    @MainActor static var onReopen: (() -> Void)?
    @MainActor static var onWillTerminate: (() -> Void)?

    private let mainMenuStabilizer = MainMenuStabilizer()

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            Self.onDidFinishLaunching?()
            self.mainMenuStabilizer.install()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated {
                Self.onReopen?()
            }
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            Self.onWillTerminate?()
        }
    }
}

// MARK: - App-Lifetime Desktop Bubble Coordinator

@MainActor
final class BubbleAppCoordinator: ObservableObject {
    let controller: BubbleDesktopController
    let stickyController: StickyDesktopController
    let starController: StarDesktopController
    let stickyStateStore: StickyStateStore
    let tiltProvider: BubbleTiltProvider
    private let settingsStore: BubbleSettingsStore
    private var hasStarted = false
    private var openMemoWindowAction: (() -> Void)?

    init(store: PlannerStore, settingsStore: BubbleSettingsStore, tiltProvider: BubbleTiltProvider) {
        self.settingsStore = settingsStore
        self.tiltProvider = tiltProvider
        let stickyState = StickyStateStore()
        self.stickyStateStore = stickyState
        self.controller = BubbleDesktopController(
            store: store,
            settingsStore: settingsStore,
            tiltProvider: tiltProvider
        )
        self.stickyController = StickyDesktopController(
            store: store,
            settingsStore: settingsStore,
            stickyStateStore: stickyState
        )
        self.starController = StarDesktopController(
            store: store,
            settingsStore: settingsStore
        )
        self.controller.openMainWindowHandler = { [weak self] in
            self?.openMainWindow()
        }
        self.stickyController.openMainWindowHandler = { [weak self] in
            self?.openMainWindow()
        }
        self.starController.openMainWindowHandler = { [weak self] in
            self?.openMainWindow()
        }
    }

    func registerOpenWindow(_ action: @escaping () -> Void) {
        openMemoWindowAction = action
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        tiltProvider.syncVirtualTilt(from: settingsStore.settings)
        tiltProvider.start()
        controller.start()
        stickyController.start()
        starController.start()
    }

    func stop() {
        guard hasStarted else { return }
        hasStarted = false
        controller.stop()
        stickyController.stop()
        starController.stop()
    }

    var pendingNewEntry: Bool = false
    var pendingSection: PlannerSection?

    private var mainWindow: NSWindow? {
        NSApp.windows.first(where: {
            !($0 is BubbleStagePanel) && !($0 is BubbleDetailCardPanel) && !($0 is StickyNotePanel) && !($0 is StarStagePanel) && $0.canBecomeMain
        })
    }

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = mainWindow {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            existing.makeKeyAndOrderFront(nil)
            return
        }
        openMemoWindowAction?()
    }

    func triggerNewEntry() {
        if mainWindow != nil {
            openMainWindow()
            NotificationCenter.default.post(name: MemoAppNotification.newEntry, object: nil)
        } else {
            pendingNewEntry = true
            openMainWindow()
        }
    }

    func triggerSelectSection(_ section: PlannerSection) {
        if mainWindow != nil {
            openMainWindow()
            NotificationCenter.default.post(
                name: MemoAppNotification.selectSection,
                object: nil,
                userInfo: ["section": section.rawValue]
            )
        } else {
            pendingSection = section
            openMainWindow()
        }
    }

    func consumePendingNewEntry() -> Bool {
        let pending = pendingNewEntry
        pendingNewEntry = false
        return pending
    }

    func consumePendingSection() -> PlannerSection? {
        let pending = pendingSection
        pendingSection = nil
        return pending
    }

    func consumePendingFocusEntryID() -> String? {
        let id = controller.pendingFocusEntryID ?? stickyController.pendingFocusEntryID ?? starController.pendingFocusEntryID
        controller.pendingFocusEntryID = nil
        stickyController.pendingFocusEntryID = nil
        starController.pendingFocusEntryID = nil
        return id
    }

    func consumePendingOpenSettings() -> Bool {
        let pending = controller.pendingOpenSettings || stickyController.pendingOpenSettings || starController.pendingOpenSettings
        controller.pendingOpenSettings = false
        stickyController.pendingOpenSettings = false
        starController.pendingOpenSettings = false
        return pending
    }
}

// MARK: - Application Entry Point

@main
struct MemoApp: App {
    @NSApplicationDelegateAdaptor(MemoAppDelegate.self) private var appDelegate
    private let store: PlannerStore
    private let bubbleSettings: BubbleSettingsStore
    private let bubbleCoordinator: BubbleAppCoordinator
    private let updater: AppUpdater
    private let notifications: PlannerNotifications

    init() {
        let notifications = PlannerNotifications()
        self.notifications = notifications
        let plannerStore = PlannerStore(notifications: notifications)
        let settingsStore = BubbleSettingsStore()
        plannerStore.shouldMarkCompletedPinnedForPop = { [weak settingsStore] in
            guard let s = settingsStore?.settings else { return false }
            return s.bubblesEnabled && s.displayMode == .bubbles && s.woodenStickEnabled
        }
        let tilt = BubbleTiltProvider()
        let coordinator = BubbleAppCoordinator(
            store: plannerStore,
            settingsStore: settingsStore,
            tiltProvider: tilt
        )
        let appUpdater = AppUpdater()

        self.store = plannerStore
        self.bubbleSettings = settingsStore
        self.bubbleCoordinator = coordinator
        self.updater = appUpdater

        MemoAppDelegate.onDidFinishLaunching = { [weak coordinator, weak appUpdater] in
            coordinator?.startIfNeeded()
            appUpdater?.startBackgroundChecks()
        }
        MemoAppDelegate.onReopen = { [weak coordinator] in
            coordinator?.openMainWindow()
        }
        MemoAppDelegate.onWillTerminate = { [weak coordinator, weak appUpdater] in
            appUpdater?.stopBackgroundChecks()
            coordinator?.stop()
        }
    }

    var body: some Scene {
        Window("Memo", id: "memo") {
            PlannerView(
                store: store,
                bubbleSettings: bubbleSettings,
                tiltProvider: bubbleCoordinator.tiltProvider,
                bubbleCoordinator: bubbleCoordinator,
                updater: updater
            )
            .frame(minWidth: 720, minHeight: 460)
            .background(BubbleLifecycleBridge(coordinator: bubbleCoordinator))
        }
        .defaultSize(width: 920, height: 640)
        .windowResizability(.contentMinSize)
        .commands {
            SidebarCommands()
            MemoViewMenuCommands { section in
                bubbleCoordinator.triggerSelectSection(section)
            }
            MemoFileMenuCommands(
                store: store,
                onNewEntry: { bubbleCoordinator.triggerNewEntry() },
                onImport: importEntries,
                onExport: exportEntries
            )
            MemoAppMenuCommands(
                store: store,
                bubbleSettings: bubbleSettings,
                updater: updater,
                notifications: notifications,
                coordinator: bubbleCoordinator
            )
        }
    }

    private func importEntries() {
        let panel = NSOpenPanel()
        panel.title = "Import Memo Entries"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { store.importEntries(from: url) }
    }

    private func exportEntries() {
        let panel = NSSavePanel()
        panel.title = "Export Memo Entries"
        panel.nameFieldStringValue = "Memo-\(DateText.day(.now)).json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url { store.export(to: url) }
    }
}

// MARK: - Isolated Command Groups

private struct MemoViewMenuCommands: Commands {
    let onSelectSection: (PlannerSection) -> Void

    private static let sections: [(PlannerSection, String, Character)] = [
        (.today, "Today", "1"),
        (.week, "This Week", "2"),
        (.projects, "Projects", "3"),
        (.all, "All Entries", "4"),
        (.tasks, "Tasks", "5"),
        (.exams, "Exams", "6"),
        (.study, "Study", "7"),
        (.calendar, "Calendar", "8"),
        (.completed, "Completed", "9")
    ]

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Toggle Toolbar") {
                NSApp.sendAction(#selector(NSWindow.toggleToolbarShown(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
            ForEach(Self.sections, id: \.0) { section, title, key in
                Button(title) {
                    onSelectSection(section)
                }
                .keyboardShortcut(KeyEquivalent(key), modifiers: .command)
            }
            Divider()
            Button("Enter Full Screen") {
                NSApp.sendAction(#selector(NSWindow.toggleFullScreen(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .control])
        }
    }
}

private struct MemoFileMenuCommands: Commands {
    @ObservedObject var store: PlannerStore
    let onNewEntry: () -> Void
    let onImport: () -> Void
    let onExport: () -> Void

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Entry", action: onNewEntry)
                .keyboardShortcut("n")
            Divider()
            Button("Import Entries…", action: onImport)
            Button("Export Entries…", action: onExport)
                .disabled(store.entries.isEmpty)
            Divider()
            Button("Restore Version…") { store.presentVersions() }
        }
    }
}

private struct MemoAppMenuCommands: Commands {
    @ObservedObject var store: PlannerStore
    @ObservedObject var bubbleSettings: BubbleSettingsStore
    @ObservedObject var updater: AppUpdater
    let notifications: PlannerNotifications
    let coordinator: BubbleAppCoordinator

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(updateMenuTitle) { updater.checkForUpdates(userInitiated: true) }
            Divider()
            Button("Notification Settings…") { notifications.openSystemSettings() }
            Divider()
            Button("Desktop Bubbles, Stickies & Stars…") {
                coordinator.controller.openBubbleSettings()
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])
            Menu("Desktop Mode") {
                ForEach(DesktopDisplayMode.allCases) { mode in
                    Button {
                        bubbleSettings.update { $0.displayMode = mode }
                    } label: {
                        HStack {
                            Label(mode.title, systemImage: mode.symbol)
                            if bubbleSettings.settings.displayMode == mode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            Button(tidyMenuTitle) {
                NotificationCenter.default.post(name: BubbleAppNotification.arrangeBubbles, object: nil)
            }
            .keyboardShortcut("b", modifiers: [.command, .option])
            .disabled(store.pinnedEntries.isEmpty || !bubbleSettings.settings.bubblesEnabled)
        }
    }

    private var tidyMenuTitle: String {
        switch bubbleSettings.settings.displayMode {
        case .bubbles: "Tidy Desktop Bubbles"
        case .stickies: "Rearrange Stickies"
        case .stars: "Re-establish Star Orbits"
        }
    }

    private var updateMenuTitle: String {
        if let update = updater.availableUpdate {
            return "Install Update (\(update.version.displayString))…"
        }
        return "Check for Updates…"
    }
}

// MARK: - Window Open Action Bridge

/// Registers SwiftUI's `openWindow` action with the app-lifetime bubble coordinator
/// without tearing down desktop bubbles when the main Memo window is closed.
struct BubbleLifecycleBridge: View {
    let coordinator: BubbleAppCoordinator
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                coordinator.registerOpenWindow {
                    openWindow(id: "memo")
                }
                coordinator.startIfNeeded()
            }
    }
}
