import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NewEntryAction {
    let run: () -> Void
    func callAsFunction() { run() }
}

struct NewEntryKey: FocusedValueKey {
    typealias Value = NewEntryAction
}

extension FocusedValues {
    var newMemoEntry: NewEntryAction? {
        get { self[NewEntryKey.self] }
        set { self[NewEntryKey.self] = newValue }
    }
}

// MARK: - App Delegate (Keeps Desktop Bubbles Alive After Main Window Closes)

final class MemoAppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var onDidFinishLaunching: (() -> Void)?
    @MainActor static var onReopen: (() -> Void)?
    @MainActor static var onWillTerminate: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            Self.onDidFinishLaunching?()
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

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: {
            !($0 is BubbleStagePanel) && !($0 is BubbleDetailCardPanel) && !($0 is StickyNotePanel) && !($0 is StarStagePanel) && $0.canBecomeMain
        }) {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            existing.makeKeyAndOrderFront(nil)
            return
        }
        openMemoWindowAction?()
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
    @StateObject private var store: PlannerStore
    @StateObject private var bubbleSettings: BubbleSettingsStore
    @StateObject private var bubbleCoordinator: BubbleAppCoordinator
    @StateObject private var updater: AppUpdater
    private let notifications: PlannerNotifications
    @FocusedValue(\.newMemoEntry) private var newEntry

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

        _store = StateObject(wrappedValue: plannerStore)
        _bubbleSettings = StateObject(wrappedValue: settingsStore)
        _bubbleCoordinator = StateObject(wrappedValue: coordinator)
        _updater = StateObject(wrappedValue: appUpdater)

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
            CommandGroup(replacing: .undoRedo) {
                Button(undoMenuTitle) { performUndo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!store.canUndo)
            }
            CommandGroup(replacing: .newItem) {
                Button("New Entry") { newEntry?() }
                    .keyboardShortcut("n")
                    .disabled(newEntry == nil)
                Divider()
                Button("Import Entries…", action: importEntries)
                Button("Export Entries…", action: exportEntries)
                    .disabled(store.entries.isEmpty)
                Divider()
                Button("Restore Version…") { store.presentVersions() }
            }
            CommandGroup(after: .appInfo) {
                Button(updateMenuTitle) { updater.checkForUpdates(userInitiated: true) }
                Divider()
                Button("Notification Settings…") { notifications.openSystemSettings() }
                Divider()
                Button("Desktop Bubbles, Stickies & Stars…") {
                    bubbleCoordinator.controller.openBubbleSettings()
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
    }

    private var tidyMenuTitle: String {
        switch bubbleSettings.settings.displayMode {
        case .bubbles: "Tidy Desktop Bubbles"
        case .stickies: "Tidy Desktop Stickies"
        case .stars: "Re-establish Star Orbits"
        }
    }

    private var updateMenuTitle: String {
        if let update = updater.availableUpdate {
            return "Install Update (\(update.version.displayString))…"
        }
        return "Check for Updates…"
    }

    private var undoMenuTitle: String {
        if let label = store.undoLabel { return "Undo \(label)" }
        return "Undo"
    }

    /// Let a focused text field handle ⌘Z itself; otherwise undo the planner change.
    private func performUndo() {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
            textView.undoManager?.undo()
        } else {
            store.undo()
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
