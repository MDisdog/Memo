import AppKit
import Combine
import QuartzCore
import SwiftUI

// MARK: - Borderless Floating / Desktop Sticky Panel

final class StickyNotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Allow shadow-inset padding to straddle `visibleFrame` edges cleanly.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

// MARK: - Desktop Stickies Window Controller

@MainActor
final class StickyDesktopController: NSObject, ObservableObject {
    private let store: PlannerStore
    private let settingsStore: BubbleSettingsStore
    private let stickyStateStore: StickyStateStore

    private var panels: [String: StickyNotePanel] = [:]
    private var viewModels: [String: StickyNoteViewModel] = [:]
    private var cardFrames: [String: CGRect] = [:]

    private var activeDragID: String?
    private var dragStartPanelOrigin: CGPoint = .zero
    private var dragStartCardFrame: CGRect = .zero
    private var dragStartMouseLocation: CGPoint = .zero
    private var lastAppliedDragCursor: CGPoint?
    private var settlingIDs: Set<String> = []
    private var arrangeAnimationGeneration: Int = 0

    private var activeResizeID: String?
    private var activeResizeEdge: StickyResizeEdge = .bottomRight
    private var resizeStartFrame: CGRect = .zero
    private var resizeStartMouseLocation: CGPoint = .zero
    private var resizeBounds: CGRect = .zero
    private var lastAppliedResizeCursor: CGPoint?

    private var interactionDisplayLink: CADisplayLink?
    private var interactionFallbackTimer: Timer?

    private var cancellables: Set<AnyCancellable> = []
    private var isRunning = false

    var openMainWindowHandler: (() -> Void)?
    var pendingFocusEntryID: String?
    var pendingOpenSettings: Bool = false

    init(
        store: PlannerStore,
        settingsStore: BubbleSettingsStore,
        stickyStateStore: StickyStateStore
    ) {
        self.store = store
        self.settingsStore = settingsStore
        self.stickyStateStore = stickyStateStore
        super.init()
    }

    deinit {
        interactionDisplayLink?.invalidate()
        interactionFallbackTimer?.invalidate()
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true

        store.$entries
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconcileStickies()
            }
            .store(in: &cancellables)

        settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconcileStickies()
            }
            .store(in: &cancellables)

        stickyStateStore.$states
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconcileStickies()
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleArrangeRequested),
            name: BubbleAppNotification.arrangeBubbles,
            object: nil
        )

        reconcileStickies()
    }

    func stop() {
        stopInteractionLoop()
        flushPendingEdits()
        cancellables.removeAll()
        NotificationCenter.default.removeObserver(self)
        tearDownAllStickies()
        isRunning = false
    }

    var desktopBounds: CGRect {
        if let main = NSScreen.main {
            return main.visibleFrame
        }
        if let first = NSScreen.screens.first {
            return first.visibleFrame
        }
        return CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func screenBounds(for cardFrame: CGRect) -> CGRect {
        StickyLayoutGeometry.resolvedScreenBounds(
            for: cardFrame,
            screenFrames: NSScreen.screens.map { ($0.frame, $0.visibleFrame) },
            fallback: desktopBounds
        )
    }

    private func windowLevel(for appearance: StickyResolvedAppearance) -> NSWindow.Level {
        if appearance.floatAboveWindows {
            return .floating
        }
        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    private func panelFrame(forCardFrame rect: CGRect) -> NSRect {
        let inset = StickyLayoutGeometry.shadowInset
        return rect.insetBy(dx: -inset, dy: -inset)
    }

    // MARK: Reconcile

    func reconcileStickies() {
        let settings = settingsStore.settings
        guard settings.bubblesEnabled, settings.displayMode == .stickies else {
            flushPendingEdits()
            tearDownAllStickies()
            return
        }

        let pinned = store.pinnedEntries
        let activeIDs = Set(pinned.map(\.id))

        for existingID in Array(panels.keys) where !activeIDs.contains(existingID) {
            removeSticky(id: existingID)
        }

        let bounds = desktopBounds
        var placedFrames: [CGRect] = Array(cardFrames.values)

        for (index, entry) in pinned.enumerated() {
            let noteState = stickyStateStore.state(for: entry.id)
            let appearance = StickyResolvedAppearance.resolve(
                entry: entry,
                settings: settings,
                noteState: noteState
            )

            if let panel = panels[entry.id], let vm = viewModels[entry.id] {
                if vm.entry != entry { vm.entry = entry }
                if vm.settings != settings { vm.settings = settings }
                if vm.noteState != noteState { vm.noteState = noteState }
                if !vm.isEditingNotes && vm.draftNotes != entry.notes {
                    vm.draftNotes = entry.notes
                }

                let desiredLevel = windowLevel(for: appearance)
                if panel.level != desiredLevel {
                    panel.level = desiredLevel
                }

                if activeDragID != entry.id && activeResizeID != entry.id && !settlingIDs.contains(entry.id) {
                    let resolvedFrame = resolvedCardFrame(
                        for: entry.id,
                        index: index,
                        noteState: noteState,
                        settings: settings,
                        bounds: bounds,
                        existingFrames: placedFrames
                    )
                    if cardFrames[entry.id] != resolvedFrame {
                        cardFrames[entry.id] = resolvedFrame
                        let targetPanelFrame = panelFrame(forCardFrame: resolvedFrame)
                        if panel.frame != targetPanelFrame {
                            panel.setFrame(targetPanelFrame, display: true)
                        }
                    }
                }

                if !panel.isVisible {
                    panel.orderFrontRegardless()
                }
            } else {
                let cardFrame = resolvedCardFrame(
                    for: entry.id,
                    index: index,
                    noteState: noteState,
                    settings: settings,
                    bounds: bounds,
                    existingFrames: placedFrames
                )
                placedFrames.append(cardFrame)
                spawnSticky(
                    entry: entry,
                    settings: settings,
                    noteState: noteState,
                    appearance: appearance,
                    cardFrame: cardFrame
                )
            }
        }
    }

    private func resolvedCardFrame(
        for id: String,
        index: Int,
        noteState: StickyNoteState,
        settings: BubbleSettings,
        bounds: CGRect,
        existingFrames: [CGRect]
    ) -> CGRect {
        let defaultW = CGFloat(settings.sticky.clamped.defaultWidth)
        let defaultH = CGFloat(settings.sticky.clamped.defaultHeight)

        let width = noteState.width.map { CGFloat($0) } ?? defaultW
        let expandedHeight = noteState.height.map { CGFloat($0) } ?? defaultH
        let height = noteState.isCollapsed ? StickyLayoutGeometry.collapsedHeight : expandedHeight

        if let ox = noteState.originX, let oy = noteState.originY {
            // Keep top edge anchored if height tracks global default or collapsed state
            if let current = cardFrames[id], abs(current.height - height) > 0.5 {
                let anchoredY = current.maxY - height
                let candidate = CGRect(x: CGFloat(ox), y: anchoredY, width: width, height: height)
                return StickyLayoutGeometry.clampedFrame(
                    candidate,
                    in: screenBounds(for: candidate),
                    isCollapsed: noteState.isCollapsed
                )
            }
            let candidate = CGRect(x: CGFloat(ox), y: CGFloat(oy), width: width, height: height)
            return StickyLayoutGeometry.clampedFrame(
                candidate,
                in: screenBounds(for: candidate),
                isCollapsed: noteState.isCollapsed
            )
        }

        if let current = cardFrames[id] {
            let anchoredY = current.maxY - height
            let candidate = CGRect(x: current.origin.x, y: anchoredY, width: width, height: height)
            return StickyLayoutGeometry.clampedFrame(
                candidate,
                in: screenBounds(for: candidate),
                isCollapsed: noteState.isCollapsed
            )
        }

        let cascaded = StickyLayoutGeometry.defaultCascadeFrame(
            index: index,
            size: CGSize(width: width, height: expandedHeight),
            bounds: bounds,
            existingFrames: existingFrames
        )
        if noteState.isCollapsed {
            return StickyLayoutGeometry.clampedFrame(
                CGRect(
                    x: cascaded.origin.x,
                    y: cascaded.maxY - StickyLayoutGeometry.collapsedHeight,
                    width: cascaded.width,
                    height: StickyLayoutGeometry.collapsedHeight
                ),
                in: bounds,
                isCollapsed: true
            )
        }
        return cascaded
    }

    private func spawnSticky(
        entry: Entry,
        settings: BubbleSettings,
        noteState: StickyNoteState,
        appearance: StickyResolvedAppearance,
        cardFrame: CGRect
    ) {
        let vm = StickyNoteViewModel(entry: entry, settings: settings, noteState: noteState)
        wireCallbacks(for: entry.id, viewModel: vm)

        let targetPanelFrame = panelFrame(forCardFrame: cardFrame)
        let panel = StickyNotePanel(
            contentRect: targetPanelFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.level = windowLevel(for: appearance)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false

        let hostingView = NSHostingView(rootView: StickyNoteHostView(viewModel: vm))
        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        panel.setFrame(targetPanelFrame, display: true)
        panel.orderFrontRegardless()

        panels[entry.id] = panel
        viewModels[entry.id] = vm
        cardFrames[entry.id] = cardFrame
    }

    private func wireCallbacks(for entryID: String, viewModel vm: StickyNoteViewModel) {
        vm.onDragStart = { [weak self] cursor in
            self?.beginDrag(id: entryID, startCursor: cursor)
        }
        vm.onDragMove = { [weak self] cursor in
            self?.updateDrag(id: entryID, cursor: cursor)
        }
        vm.onDragEnd = { [weak self] cursor in
            self?.endDrag(id: entryID, endCursor: cursor)
        }
        vm.onBringToFront = { [weak self] in
            self?.panels[entryID]?.orderFront(nil)
        }
        vm.onResizeStart = { [weak self] edge in
            self?.beginResize(id: entryID, edge: edge)
        }
        vm.onResizeDelta = { [weak self] delta in
            self?.updateResize(id: entryID, delta: delta)
        }
        vm.onResizeEnd = { [weak self] in
            self?.endResize(id: entryID)
        }
        vm.onDoubleClickHeader = { [weak self] in
            self?.toggleCollapse(id: entryID)
        }
        vm.onContextMenu = { [weak self] event in
            self?.presentContextMenu(entryID: entryID, event: event)
        }
        vm.onCommitNotes = { [weak self] newNotes in
            self?.store.updateNotes(entryID, notes: newNotes)
        }
        vm.onToggleComplete = { [weak self] in
            self?.flushPendingEdit(for: entryID)
            self?.store.toggle(entryID)
        }
        vm.onUnpin = { [weak self] in
            self?.flushPendingEdit(for: entryID)
            self?.store.togglePin(entryID)
        }
        vm.onEditInMemo = { [weak self] in
            self?.flushPendingEdit(for: entryID)
            self?.openEntryInMemo(entryID)
        }
        vm.onUpdateState = { [weak self] transform in
            self?.stickyStateStore.update(entryID, transform)
        }
        vm.onResetState = { [weak self] in
            self?.stickyStateStore.resetVisualOverrides(for: entryID)
        }
        vm.onMakePanelKey = { [weak self] in
            guard let panel = self?.panels[entryID] else { return }
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func removeSticky(id: String) {
        flushPendingEdit(for: id)
        if activeDragID == id {
            if let panel = panels[id] {
                panel.enableCursorRects()
                panel.resetCursorRects()
            }
            NSCursor.pop()
            activeDragID = nil
            lastAppliedDragCursor = nil
            if activeResizeID == nil {
                stopInteractionLoop()
            }
        }
        if activeResizeID == id {
            activeResizeID = nil
            if activeDragID == nil {
                stopInteractionLoop()
            }
        }
        settlingIDs.remove(id)
        panels[id]?.orderOut(nil)
        panels[id]?.close()
        panels[id] = nil
        viewModels[id] = nil
        cardFrames[id] = nil
    }

    private func tearDownAllStickies() {
        stopInteractionLoop()
        if let dragID = activeDragID {
            panels[dragID]?.enableCursorRects()
            panels[dragID]?.resetCursorRects()
            NSCursor.pop()
        }
        for id in Array(panels.keys) {
            panels[id]?.orderOut(nil)
            panels[id]?.close()
        }
        panels.removeAll()
        viewModels.removeAll()
        cardFrames.removeAll()
        settlingIDs.removeAll()
        activeDragID = nil
        lastAppliedDragCursor = nil
        activeResizeID = nil
    }

    // MARK: VSync Resize Loop (60–120 Hz, Zero Idle CPU)

    private func startInteractionLoop() {
        guard interactionDisplayLink == nil && interactionFallbackTimer == nil else { return }

        if let screen = panels[activeDragID ?? activeResizeID ?? ""]?.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let link = screen.displayLink(target: self, selector: #selector(interactionDisplayLinkTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            interactionDisplayLink = link
        } else {
            let timer = Timer(
                timeInterval: 1.0 / 60.0,
                target: self,
                selector: #selector(interactionFallbackTick),
                userInfo: nil,
                repeats: true
            )
            timer.tolerance = 0.002
            RunLoop.main.add(timer, forMode: .common)
            interactionFallbackTimer = timer
        }
    }

    private func stopInteractionLoop() {
        interactionDisplayLink?.invalidate()
        interactionDisplayLink = nil
        interactionFallbackTimer?.invalidate()
        interactionFallbackTimer = nil
    }

    @objc private func interactionDisplayLinkTick(_ link: CADisplayLink) {
        stepInteraction()
    }

    @objc private func interactionFallbackTick() {
        stepInteraction()
    }

    private func stepInteraction() {
        let cursor = NSEvent.mouseLocation

        if let dragID = activeDragID, let panel = panels[dragID] {
            if lastAppliedDragCursor == cursor { return }
            lastAppliedDragCursor = cursor
            applyDragStep(id: dragID, panel: panel, cursor: cursor)
        } else if let resizeID = activeResizeID, let panel = panels[resizeID] {
            if lastAppliedResizeCursor == cursor { return }
            lastAppliedResizeCursor = cursor
            let delta = CGSize(
                width: cursor.x - resizeStartMouseLocation.x,
                height: cursor.y - resizeStartMouseLocation.y
            )
            applyResizeStep(id: resizeID, panel: panel, delta: delta)
        } else {
            stopInteractionLoop()
        }
    }

    private func applyDragStep(id: String, panel: StickyNotePanel, cursor: CGPoint) {
        let inset = StickyLayoutGeometry.shadowInset
        let rawX = dragStartPanelOrigin.x + (cursor.x - dragStartMouseLocation.x)
        let rawY = dragStartPanelOrigin.y + (cursor.y - dragStartMouseLocation.y)
        let scale = max(panel.backingScaleFactor, 1.0)
        let alignedOrigin = CGPoint(
            x: round(rawX * scale) / scale,
            y: round(rawY * scale) / scale
        )
        cardFrames[id] = CGRect(
            x: alignedOrigin.x + inset,
            y: alignedOrigin.y + inset,
            width: dragStartCardFrame.width,
            height: dragStartCardFrame.height
        )
        if panel.frame.origin != alignedOrigin {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrameOrigin(alignedOrigin)
            CATransaction.commit()
        }
    }

    private func applyResizeStep(id: String, panel: StickyNotePanel, delta: CGSize) {
        let newFrame = StickyLayoutGeometry.resizedFrame(
            from: resizeStartFrame,
            screenDelta: delta,
            edge: activeResizeEdge,
            bounds: resizeBounds
        )
        let scale = max(panel.backingScaleFactor, 1.0)
        let inset = StickyLayoutGeometry.shadowInset
        let alignedW = round((newFrame.width + inset * 2) * scale) / scale
        let alignedH = round((newFrame.height + inset * 2) * scale) / scale
        let anchorMaxY = round((resizeStartFrame.maxY + inset) * scale) / scale
        let alignedY = anchorMaxY - alignedH
        let alignedX: CGFloat
        if activeResizeEdge == .left || activeResizeEdge == .bottomLeft {
            let anchorMaxX = round((resizeStartFrame.maxX + inset) * scale) / scale
            alignedX = anchorMaxX - alignedW
        } else {
            alignedX = round((resizeStartFrame.minX - inset) * scale) / scale
        }
        let alignedPanelFrame = CGRect(
            x: alignedX,
            y: alignedY,
            width: alignedW,
            height: alignedH
        )
        cardFrames[id] = CGRect(
            x: alignedX + inset,
            y: alignedY + inset,
            width: alignedW - inset * 2,
            height: alignedH - inset * 2
        )
        if panel.frame != alignedPanelFrame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrame(alignedPanelFrame, display: true)
            CATransaction.commit()
        }
    }

    // MARK: Drag, Resize & Collapse

    private func beginDrag(id: String, startCursor: CGPoint) {
        guard activeDragID == nil,
              activeResizeID == nil,
              let panel = panels[id],
              let startCard = cardFrames[id] else { return }
        let noteState = stickyStateStore.state(for: id)
        guard !noteState.isLocked else { return }

        if settlingIDs.remove(id) != nil {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                panel.animator().setFrameOrigin(panel.frame.origin)
            }
        }

        let inset = StickyLayoutGeometry.shadowInset
        activeDragID = id
        dragStartPanelOrigin = panel.frame.origin
        dragStartCardFrame = CGRect(
            x: panel.frame.origin.x + inset,
            y: panel.frame.origin.y + inset,
            width: startCard.width,
            height: startCard.height
        )
        dragStartMouseLocation = startCursor
        lastAppliedDragCursor = startCursor

        viewModels[id]?.isInteracting = true
        panel.orderFront(nil)
        panel.disableCursorRects()
        NSCursor.closedHand.push()
        startInteractionLoop()
    }

    private func updateDrag(id: String, cursor: CGPoint) {
        guard activeDragID == id, let panel = panels[id] else { return }
        if interactionDisplayLink == nil && interactionFallbackTimer == nil {
            applyDragStep(id: id, panel: panel, cursor: cursor)
        }
    }

    private func endDrag(id: String, endCursor: CGPoint) {
        guard activeDragID == id else { return }
        let capturedPanel = panels[id]
        let capturedStartCard = dragStartCardFrame

        defer {
            stopInteractionLoop()
            NSCursor.pop()
            if let capturedPanel {
                capturedPanel.enableCursorRects()
                capturedPanel.resetCursorRects()
            }
            activeDragID = nil
            lastAppliedDragCursor = nil
            viewModels[id]?.isInteracting = false
        }

        guard let panel = capturedPanel else { return }
        applyDragStep(id: id, panel: panel, cursor: endCursor)

        let inset = StickyLayoutGeometry.shadowInset
        let noteState = stickyStateStore.state(for: id)
        let droppedCardFrame = CGRect(
            x: panel.frame.origin.x + inset,
            y: panel.frame.origin.y + inset,
            width: capturedStartCard.width,
            height: capturedStartCard.height
        )
        let targetBounds = screenBounds(for: droppedCardFrame)
        let otherFrames = cardFrames.compactMap { $0.key == id ? nil : $0.value }
        let settled = StickyLayoutGeometry.settledDropFrame(
            droppedFrame: droppedCardFrame,
            startFrame: capturedStartCard,
            bounds: targetBounds,
            otherFrames: otherFrames,
            isCollapsed: noteState.isCollapsed,
            snapEnabled: settingsStore.settings.sticky.snapToEdgesEnabled,
            optionBypass: NSEvent.modifierFlags.contains(.option),
            snapThreshold: 8.0,
            neighborProximity: 72.0
        )
        guard settled.didMove else { return }

        let scale = max(panel.backingScaleFactor, 1.0)
        let alignedPanelOrigin = CGPoint(
            x: round((settled.frame.origin.x - inset) * scale) / scale,
            y: round((settled.frame.origin.y - inset) * scale) / scale
        )
        let alignedCardFrame = CGRect(
            x: alignedPanelOrigin.x + inset,
            y: alignedPanelOrigin.y + inset,
            width: settled.frame.width,
            height: settled.frame.height
        )
        cardFrames[id] = alignedCardFrame

        if settled.didSnap {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }

        if hypot(panel.frame.origin.x - alignedPanelOrigin.x, panel.frame.origin.y - alignedPanelOrigin.y) > 0.5 {
            settlingIDs.insert(id)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrameOrigin(alignedPanelOrigin)
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.settlingIDs.remove(id)
                }
            })
        }

        stickyStateStore.setFrame(alignedCardFrame, for: id)
    }

    private func beginResize(id: String, edge: StickyResizeEdge) {
        guard let current = cardFrames[id] else { return }
        let noteState = stickyStateStore.state(for: id)
        guard !noteState.isLocked, !noteState.isCollapsed else { return }
        activeResizeID = id
        activeResizeEdge = edge
        resizeStartFrame = current
        resizeStartMouseLocation = NSEvent.mouseLocation
        resizeBounds = screenBounds(for: current)
        lastAppliedResizeCursor = nil
        viewModels[id]?.isInteracting = true
        panels[id]?.orderFront(nil)
        startInteractionLoop()
    }

    private func updateResize(id: String, delta: CGSize) {
        guard activeResizeID == id, let panel = panels[id] else { return }
        if interactionDisplayLink == nil && interactionFallbackTimer == nil {
            applyResizeStep(id: id, panel: panel, delta: delta)
        }
    }

    private func endResize(id: String) {
        guard activeResizeID == id else { return }
        if let panel = panels[id] {
            let cursor = NSEvent.mouseLocation
            let delta = CGSize(
                width: cursor.x - resizeStartMouseLocation.x,
                height: cursor.y - resizeStartMouseLocation.y
            )
            applyResizeStep(id: id, panel: panel, delta: delta)
        }
        activeResizeID = nil
        lastAppliedResizeCursor = nil
        stopInteractionLoop()
        viewModels[id]?.isInteracting = false
        if let finalFrame = cardFrames[id] {
            stickyStateStore.setFrame(finalFrame, for: id)
        }
    }

    private func toggleCollapse(id: String) {
        guard let current = cardFrames[id], let panel = panels[id] else { return }
        let state = stickyStateStore.state(for: id)
        let willCollapse = !state.isCollapsed
        let expandedH = state.height.map { CGFloat($0) }
            ?? CGFloat(settingsStore.settings.sticky.defaultHeight)
        let nextFrame = StickyLayoutGeometry.toggledCollapseFrame(
            currentFrame: current,
            savedExpandedHeight: expandedH,
            collapse: willCollapse,
            bounds: desktopBounds
        )
        cardFrames[id] = nextFrame
        stickyStateStore.update(id) { s in
            if willCollapse && !s.isCollapsed {
                s.height = Double(current.height)
            }
            s.originX = Double(nextFrame.origin.x)
            s.originY = Double(nextFrame.origin.y)
            s.width = Double(nextFrame.width)
            s.isCollapsed = willCollapse
        }
        panel.setFrame(panelFrame(forCardFrame: nextFrame), display: true)
    }

    func arrangeStickiesNeatly() {
        let settings = settingsStore.settings
        guard settings.bubblesEnabled,
              settings.displayMode == .stickies,
              activeDragID == nil,
              activeResizeID == nil else { return }

        flushPendingEdits()

        let bounds = desktopBounds
        let pinned = store.pinnedEntries
        guard !pinned.isEmpty else { return }

        var statesByID: [String: StickyNoteState] = [:]
        var lockedFrames: [String: CGRect] = [:]
        var placedFallback: [CGRect] = Array(cardFrames.values)

        for (index, entry) in pinned.enumerated() {
            let state = stickyStateStore.state(for: entry.id)
            statesByID[entry.id] = state
            if state.isLocked {
                if let existing = cardFrames[entry.id] {
                    lockedFrames[entry.id] = existing
                } else {
                    let fallback = resolvedCardFrame(
                        for: entry.id,
                        index: index,
                        noteState: state,
                        settings: settings,
                        bounds: bounds,
                        existingFrames: placedFallback
                    )
                    lockedFrames[entry.id] = fallback
                    placedFallback.append(fallback)
                }
            }
        }

        let placements = StickyLayoutGeometry.rearrangedLayout(
            entries: pinned,
            states: statesByID,
            lockedFrames: lockedFrames,
            settings: settings.sticky,
            bounds: bounds
        )
        guard !placements.isEmpty else { return }

        let inset = StickyLayoutGeometry.shadowInset
        var alignedPlacements: [StickyRearrangedPlacement] = []
        alignedPlacements.reserveCapacity(placements.count)
        var targetPanelFrames: [(panel: StickyNotePanel, frame: NSRect)] = []
        targetPanelFrames.reserveCapacity(placements.count)

        for placement in placements {
            let isCollapsed = statesByID[placement.id]?.isCollapsed ?? false
            let scale = max(panels[placement.id]?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1.0, 1.0)
            let alignedW = round(placement.frame.width * scale) / scale
            let alignedH = isCollapsed
                ? StickyLayoutGeometry.collapsedHeight
                : round(placement.frame.height * scale) / scale
            let alignedX = round(placement.frame.origin.x * scale) / scale
            let alignedY = round(placement.frame.origin.y * scale) / scale
            let clampedCard = StickyLayoutGeometry.clampedFrame(
                CGRect(x: alignedX, y: alignedY, width: alignedW, height: alignedH),
                in: bounds,
                isCollapsed: isCollapsed
            )
            let alignedExpandedH = min(
                max(round(placement.expandedHeight * scale) / scale, StickyLayoutGeometry.minHeight),
                StickyLayoutGeometry.maxHeight
            )
            let finalPlacement = StickyRearrangedPlacement(
                id: placement.id,
                frame: clampedCard,
                expandedHeight: alignedExpandedH,
                urgencyScore: placement.urgencyScore
            )
            alignedPlacements.append(finalPlacement)
            cardFrames[placement.id] = clampedCard

            if let panel = panels[placement.id] {
                let targetPanelOrigin = CGPoint(
                    x: round((clampedCard.origin.x - inset) * scale) / scale,
                    y: round((clampedCard.origin.y - inset) * scale) / scale
                )
                let targetPanelSize = CGSize(
                    width: round((clampedCard.width + inset * 2) * scale) / scale,
                    height: round((clampedCard.height + inset * 2) * scale) / scale
                )
                targetPanelFrames.append((panel, NSRect(origin: targetPanelOrigin, size: targetPanelSize)))
            }
        }

        arrangeAnimationGeneration += 1
        let generation = arrangeAnimationGeneration
        let movedIDs = Set(alignedPlacements.map(\.id))
        settlingIDs.formUnion(movedIDs)

        stickyStateStore.applyRearrangedLayout(alignedPlacements)

        for placement in alignedPlacements.reversed() {
            panels[placement.id]?.orderFront(nil)
        }

        let duration: TimeInterval = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.26
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            for (panel, targetFrame) in targetPanelFrames {
                panel.animator().setFrame(targetFrame, display: true)
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.arrangeAnimationGeneration == generation else { return }
                self.settlingIDs.subtract(movedIDs)
            }
        })

        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    // MARK: Inline Editing Flush

    func flushPendingEdits() {
        for id in Array(viewModels.keys) {
            flushPendingEdit(for: id)
        }
    }

    private func flushPendingEdit(for id: String) {
        guard let vm = viewModels[id],
              let latest = vm.flushDraftIfNeeded(),
              let entry = store.entries.first(where: { $0.id == id }) else { return }
        if latest.trimmingCharacters(in: .whitespacesAndNewlines) != entry.notes {
            store.updateNotes(id, notes: latest)
        }
    }

    // MARK: Notifications

    @objc private func handleScreenParametersChanged() {
        reconcileStickies()
    }

    @objc private func handleArrangeRequested() {
        arrangeStickiesNeatly()
    }

    // MARK: Main Memo Window & Context Menu

    func openEntryInMemo(_ entryID: String) {
        if hasVisibleMainWindow() {
            activateMainMemoWindow()
            NotificationCenter.default.post(
                name: BubbleAppNotification.focusEntry,
                object: nil,
                userInfo: ["entryID": entryID]
            )
        } else {
            pendingFocusEntryID = entryID
            openMainWindowHandler?()
            activateMainMemoWindow()
        }
    }

    func openSettings() {
        if hasVisibleMainWindow() {
            activateMainMemoWindow()
            NotificationCenter.default.post(name: BubbleAppNotification.openSettings, object: nil)
        } else {
            pendingOpenSettings = true
            openMainWindowHandler?()
            activateMainMemoWindow()
        }
    }

    private func hasVisibleMainWindow() -> Bool {
        NSApp.windows.contains { win in
            !(win is BubbleStagePanel) && !(win is StickyNotePanel) && !(win is StarStagePanel)
                && win.canBecomeMain && (win.isVisible || win.isMiniaturized)
        }
    }

    private func activateMainMemoWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows
        where !(window is BubbleStagePanel) && !(window is StickyNotePanel) && !(window is StarStagePanel) && window.canBecomeMain {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func presentContextMenu(entryID: String, event: NSEvent) {
        guard let entry = store.entries.first(where: { $0.id == entryID }),
              let panel = panels[entryID],
              let hostView = panel.contentView else { return }

        let state = stickyStateStore.state(for: entryID)
        let menu = NSMenu()
        menu.autoenablesItems = false

        let completeItem = NSMenuItem(
            title: entry.done ? "Reopen" : "Mark Complete",
            action: #selector(menuToggleComplete(_:)),
            keyEquivalent: ""
        )
        completeItem.target = self
        completeItem.representedObject = entryID
        completeItem.image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)
        menu.addItem(completeItem)

        let openItem = NSMenuItem(
            title: "Edit in Memo…",
            action: #selector(menuEditEntry(_:)),
            keyEquivalent: ""
        )
        openItem.target = self
        openItem.representedObject = entryID
        openItem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        menu.addItem(openItem)

        menu.addItem(.separator())

        // Color submenu
        let colorSubmenu = NSMenu()
        let activeColor = BubbleColor.normalize(state.colorHex) ?? BubbleColor.normalize(entry.bubbleColorHex)
        for swatch in StickyColor.swatches {
            let item = NSMenuItem(
                title: swatch.name,
                action: #selector(menuPickStickyColor(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = [entryID, swatch.hex]
            item.image = Self.makeSwatchIcon(hex: swatch.hex)
            item.state = (activeColor == swatch.hex) ? .on : .off
            colorSubmenu.addItem(item)
        }
        colorSubmenu.addItem(.separator())
        let defaultColorItem = NSMenuItem(
            title: "Use Default Color",
            action: #selector(menuPickStickyColor(_:)),
            keyEquivalent: ""
        )
        defaultColorItem.target = self
        defaultColorItem.representedObject = [entryID, ""]
        defaultColorItem.state = (state.colorHex == nil && entry.bubbleColorHex == nil) ? .on : .off
        colorSubmenu.addItem(defaultColorItem)

        let colorRoot = NSMenuItem(title: "Sticky Color", action: nil, keyEquivalent: "")
        colorRoot.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
        colorRoot.submenu = colorSubmenu
        menu.addItem(colorRoot)

        // Transparency submenu
        let opacitySubmenu = NSMenu()
        let presets: [(String, Double)] = [
            ("20%", 0.20), ("40%", 0.40), ("60%", 0.60),
            ("80%", 0.80), ("90%", 0.90), ("100% (Solid)", 1.00)
        ]
        for (title, val) in presets {
            let item = NSMenuItem(
                title: title,
                action: #selector(menuPickOpacity(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = [entryID, val] as [Any]
            if let currentOp = state.opacity, abs(currentOp - val) < 0.02 {
                item.state = .on
            }
            opacitySubmenu.addItem(item)
        }
        opacitySubmenu.addItem(.separator())
        let defaultOpacityItem = NSMenuItem(
            title: "Use Default Transparency",
            action: #selector(menuPickOpacity(_:)),
            keyEquivalent: ""
        )
        defaultOpacityItem.target = self
        defaultOpacityItem.representedObject = [entryID, -1.0] as [Any]
        defaultOpacityItem.state = (state.opacity == nil) ? .on : .off
        opacitySubmenu.addItem(defaultOpacityItem)

        let opacityRoot = NSMenuItem(title: "Transparency", action: nil, keyEquivalent: "")
        opacityRoot.image = NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: nil)
        opacityRoot.submenu = opacitySubmenu
        menu.addItem(opacityRoot)

        let collapseItem = NSMenuItem(
            title: state.isCollapsed ? "Expand Note" : "Collapse Note",
            action: #selector(menuToggleCollapse(_:)),
            keyEquivalent: ""
        )
        collapseItem.target = self
        collapseItem.representedObject = entryID
        menu.addItem(collapseItem)

        let floatValue = state.floatAboveWindows ?? settingsStore.settings.floatAboveWindows
        let floatItem = NSMenuItem(
            title: "Float Above Windows",
            action: #selector(menuToggleFloat(_:)),
            keyEquivalent: ""
        )
        floatItem.target = self
        floatItem.representedObject = entryID
        floatItem.state = floatValue ? .on : .off
        menu.addItem(floatItem)

        let lockItem = NSMenuItem(
            title: "Lock Position & Size",
            action: #selector(menuToggleLock(_:)),
            keyEquivalent: ""
        )
        lockItem.target = self
        lockItem.representedObject = entryID
        lockItem.state = state.isLocked ? .on : .off
        menu.addItem(lockItem)

        let resetItem = NSMenuItem(
            title: "Reset Note Style to Defaults",
            action: #selector(menuResetStyle(_:)),
            keyEquivalent: ""
        )
        resetItem.target = self
        resetItem.representedObject = entryID
        resetItem.isEnabled = state.hasVisualOverrides
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let tidyItem = NSMenuItem(
            title: "Rearrange Stickies",
            action: #selector(menuArrangeStickies(_:)),
            keyEquivalent: ""
        )
        tidyItem.target = self
        tidyItem.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: nil)
        menu.addItem(tidyItem)

        let switchItem = NSMenuItem(
            title: "Switch to Desktop Bubbles",
            action: #selector(menuSwitchToBubbles(_:)),
            keyEquivalent: ""
        )
        switchItem.target = self
        switchItem.image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: nil)
        menu.addItem(switchItem)

        let switchToStarsItem = NSMenuItem(
            title: "Switch to Star Mode",
            action: #selector(menuSwitchToStars(_:)),
            keyEquivalent: ""
        )
        switchToStarsItem.target = self
        switchToStarsItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        menu.addItem(switchToStarsItem)

        let unpinItem = NSMenuItem(
            title: "Unpin from Desktop",
            action: #selector(menuUnpinEntry(_:)),
            keyEquivalent: ""
        )
        unpinItem.target = self
        unpinItem.representedObject = entryID
        unpinItem.image = NSImage(systemSymbolName: "pin.slash", accessibilityDescription: nil)
        menu.addItem(unpinItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Desktop Stickies Settings…",
            action: #selector(menuOpenSettings(_:)),
            keyEquivalent: ""
        )
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        NSMenu.popUpContextMenu(menu, with: event, for: hostView)
    }

    @objc private func menuToggleComplete(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        flushPendingEdit(for: id)
        store.toggle(id)
    }

    @objc private func menuEditEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        flushPendingEdit(for: id)
        openEntryInMemo(id)
    }

    @objc private func menuPickStickyColor(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        let id = pair[0]
        let hex = pair[1]
        if hex.isEmpty {
            stickyStateStore.update(id) { $0.colorHex = nil }
            store.setBubbleColor(id, hex: nil)
        } else {
            stickyStateStore.update(id) { $0.colorHex = hex }
        }
    }

    @objc private func menuPickOpacity(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Any],
              pair.count == 2,
              let id = pair[0] as? String,
              let val = pair[1] as? Double else { return }
        stickyStateStore.update(id) { $0.opacity = val < 0 ? nil : val }
    }

    @objc private func menuToggleCollapse(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        toggleCollapse(id: id)
    }

    @objc private func menuToggleFloat(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let current = stickyStateStore.state(for: id).floatAboveWindows ?? settingsStore.settings.floatAboveWindows
        stickyStateStore.update(id) { $0.floatAboveWindows = !current }
    }

    @objc private func menuToggleLock(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        stickyStateStore.update(id) { $0.isLocked.toggle() }
    }

    @objc private func menuResetStyle(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        stickyStateStore.resetVisualOverrides(for: id)
    }

    @objc private func menuArrangeStickies(_ sender: NSMenuItem) {
        arrangeStickiesNeatly()
    }

    @objc private func menuSwitchToBubbles(_ sender: NSMenuItem) {
        flushPendingEdits()
        settingsStore.update { $0.displayMode = .bubbles }
    }

    @objc private func menuSwitchToStars(_ sender: NSMenuItem) {
        flushPendingEdits()
        settingsStore.update { $0.displayMode = .stars }
    }

    @objc private func menuUnpinEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        flushPendingEdit(for: id)
        store.togglePin(id)
    }

    @objc private func menuOpenSettings(_ sender: NSMenuItem) {
        openSettings()
    }

    private static func makeSwatchIcon(hex: String) -> NSImage {
        let size = NSSize(width: 13, height: 13)
        return NSImage(size: size, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 0.75, dy: 0.75)
            let path = NSBezierPath(roundedRect: insetRect, xRadius: 3, yRadius: 3)
            BubbleColor.nsColor(hex).setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.25).setStroke()
            path.lineWidth = 0.85
            path.stroke()
            return true
        }
    }
}
