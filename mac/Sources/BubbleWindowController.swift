import AppKit
import Combine
import QuartzCore
import SwiftUI

// MARK: - Cross-Window Notifications

enum BubbleAppNotification {
    static let focusEntry = Notification.Name("Memo.Bubble.FocusEntry")
    static let openSettings = Notification.Name("Memo.Bubble.OpenSettings")
    static let arrangeBubbles = Notification.Name("Memo.Bubble.ArrangeBubbles")
}

// MARK: - Full-Desktop Transparent Stage Panel

final class BubbleStagePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Allow the canvasInset-padded stage panel to straddle `visibleFrame` edges cleanly.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

// MARK: - In-Window Stage View (Z-Order & Exact Circular Mouse Routing)

final class BubbleStageView: NSView {
    weak var controller: BubbleDesktopController?
    let bubblesContainerView: NSView
    let cohesionOverlayView: BubbleCohesionOverlayView
    let stickOverlayView: WoodenStickOverlayView
    private var trackingArea: NSTrackingArea?

    init(frame: NSRect, controller: BubbleDesktopController) {
        self.controller = controller
        let localBounds = NSRect(origin: .zero, size: frame.size)
        self.bubblesContainerView = NSView(frame: localBounds)
        self.cohesionOverlayView = BubbleCohesionOverlayView(frame: localBounds)
        self.stickOverlayView = WoodenStickOverlayView(frame: localBounds)
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        bubblesContainerView.wantsLayer = true
        bubblesContainerView.layer?.backgroundColor = NSColor.clear.cgColor
        bubblesContainerView.autoresizingMask = [.width, .height]
        addSubview(bubblesContainerView)

        cohesionOverlayView.autoresizingMask = [.width, .height]
        addSubview(cohesionOverlayView)

        stickOverlayView.autoresizingMask = [.width, .height]
        addSubview(stickOverlayView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func topBubbleItem(at stagePoint: NSPoint) -> BubbleItemView? {
        for subview in bubblesContainerView.subviews.reversed() {
            guard let item = subview as? BubbleItemView else { continue }
            let local = item.convert(stagePoint, from: self)
            if item.isPointInsideCircle(local) {
                return item
            }
        }
        return nil
    }

    func elevateBubbleItem(_ item: BubbleItemView) {
        bubblesContainerView.addSubview(item, positioned: .above, relativeTo: nil)
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.refreshHoverAndPassThrough()
    }

    override func mouseExited(with event: NSEvent) {
        controller?.refreshHoverAndPassThrough()
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if controller?.isPointOnWoodenStick(stagePoint: local) == true {
            controller?.handleStickMouseDown(event: event)
            return
        }
        guard let hit = topBubbleItem(at: local) else {
            controller?.refreshHoverAndPassThrough()
            return
        }
        if event.modifierFlags.contains(.control) {
            controller?.presentContextMenu(entryID: hit.entryID, event: event)
            return
        }
        // Elevate touched bubble inside bubblesContainerView so overlays & stick remain on top
        elevateBubbleItem(hit)
        controller?.handleMouseDown(entryID: hit.entryID, event: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if controller?.isChargingStick == true {
            controller?.handleStickMouseDragged(event: event)
        } else {
            controller?.handleMouseDragged(event: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if controller?.isChargingStick == true {
            controller?.handleStickMouseUp(event: event)
        } else {
            controller?.handleMouseUp(event: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let hit = topBubbleItem(at: local) else { return }
        elevateBubbleItem(hit)
        controller?.presentContextMenu(entryID: hit.entryID, event: event)
    }
}

// MARK: - Desktop Bubble Window & Simulation Controller

/// Manages ONE full-desktop transparent `BubbleStagePanel` hosting all pinned bubbles
/// rendered as physically shaded optical spheres, driven by a 60–120 Hz `CADisplayLink`
/// and Box2D v3.1.1 with zero WindowServer IPC during motion and dynamic click-through.
@MainActor
final class BubbleDesktopController: NSObject, ObservableObject {
    static let savedPositionsDefaultsKey = "Memo.DesktopBubbles.Centers"
    static let deadlineRefreshInterval: TimeInterval = 60.0

    private let store: PlannerStore
    private let settingsStore: BubbleSettingsStore
    private let tiltProvider: BubbleTiltProvider

    private var stagePanel: BubbleStagePanel?
    private var stageView: BubbleStageView?
    private var itemViews: [String: BubbleItemView] = [:]
    private var lastPushedContents: [String: BubbleContentState] = [:]
    private var hoveredID: String?
    private var activeDragID: String?
    private var savedCenters: [String: CGPoint] = [:]

    private(set) var world = BubblePhysicsWorld()
    private static let fixedPhysicsDt: TimeInterval = 1.0 / 120.0
    private var displayLink: CADisplayLink?
    private var fallbackTimer: Timer?
    private var lastStepTimestamp: TimeInterval?
    private var physicsAccumulator: TimeInterval = 0
    private var previousPositionsByID: [String: CGPoint] = [:]
    private var lastDeadlineSizeCheck: Date = .distantPast
    private var cancellables: Set<AnyCancellable> = []

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?

    private var dragGrabOffset: CGSize = .zero
    private var dragAccumulatedTravel: CGFloat = 0
    private var isRunning = false

    private var stick = WoodenStickModel()
    private var isHoveringStick = false
    private var popBursts: [BubblePopBurst] = []

    var isChargingStick: Bool { stick.isCharging }

    /// Reopens the main Memo window when it was closed by the user.
    var openMainWindowHandler: (() -> Void)?
    var pendingFocusEntryID: String?
    var pendingOpenSettings: Bool = false

    /// Overridable cursor supplier in Cocoa screen coordinates (`+y` up).
    var cursorLocationProvider: () -> CGPoint = { NSEvent.mouseLocation }

    init(store: PlannerStore, settingsStore: BubbleSettingsStore, tiltProvider: BubbleTiltProvider) {
        self.store = store
        self.settingsStore = settingsStore
        self.tiltProvider = tiltProvider
        self.savedCenters = Self.loadPersistedCenters()
        super.init()
    }

    deinit {
        displayLink?.invalidate()
        fallbackTimer?.invalidate()
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true

        store.$entries
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconcileBubbles()
            }
            .store(in: &cancellables)

        settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] newSettings in
                guard let self else { return }
                self.tiltProvider.syncVirtualTilt(from: newSettings)
                self.world.wakeAll()
                self.reconcileBubbles()
            }
            .store(in: &cancellables)

        tiltProvider.onGravityWakeNeeded = { [weak self] in
            guard let self else { return }
            let settings = self.settingsStore.settings
            guard settings.bubblesEnabled,
                  settings.displayMode == .bubbles,
                  settings.physicsEnabled,
                  settings.gravityEnabled,
                  !self.itemViews.isEmpty else { return }
            self.world.wakeAll()
            self.ensureSimulationRunning()
        }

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

        installMouseMonitors()
        tiltProvider.syncVirtualTilt(from: settingsStore.settings)
        reconcileBubbles()
    }

    func stop() {
        stopSimulationLoop()
        removeMouseMonitors()
        cancellables.removeAll()
        NotificationCenter.default.removeObserver(self)
        tearDownStagePanel()
        world = BubblePhysicsWorld()
        tiltProvider.onGravityWakeNeeded = nil
        tiltProvider.stop()
        isRunning = false
    }

    // MARK: Screen, Stage Frame & Window Level Helpers

    var desktopBounds: CGRect {
        if let main = NSScreen.main {
            return main.visibleFrame
        }
        if let first = NSScreen.screens.first {
            return first.visibleFrame
        }
        return CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func stageFrame(for bounds: CGRect) -> NSRect {
        bounds.insetBy(dx: -BubbleMetrics.canvasInset, dy: -BubbleMetrics.canvasInset)
    }

    private func desiredWindowLevel(for settings: BubbleSettings) -> NSWindow.Level {
        if settings.floatAboveWindows {
            return .floating
        }
        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    private func itemOrigin(center: CGPoint, diameter: CGFloat, stageOrigin: CGPoint) -> CGPoint {
        let size = BubbleMetrics.panelDimension(for: diameter)
        return CGPoint(
            x: (center.x - stageOrigin.x) - size * 0.5,
            y: (center.y - stageOrigin.y) - size * 0.5
        )
    }

    private func clampCenter(_ point: CGPoint, radius: CGFloat, bounds: CGRect) -> CGPoint {
        let minX = bounds.minX + radius
        let maxX = bounds.maxX - radius
        let minY = bounds.minY + radius
        let maxY = bounds.maxY - radius
        return CGPoint(
            x: maxX >= minX ? min(max(point.x, minX), maxX) : bounds.midX,
            y: maxY >= minY ? min(max(point.y, minY), maxY) : bounds.midY
        )
    }

    private func ensureStagePanel(bounds: CGRect, windowLevel: NSWindow.Level) -> BubbleStageView {
        let targetFrame = stageFrame(for: bounds)
        if let panel = stagePanel, let view = stageView {
            if panel.frame != targetFrame {
                panel.setFrame(targetFrame, display: true)
            }
            if panel.level != windowLevel {
                panel.level = windowLevel
            }
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
            return view
        }

        let panel = BubbleStagePanel(
            contentRect: targetFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = windowLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false

        let localBounds = NSRect(origin: .zero, size: targetFrame.size)
        let stage = BubbleStageView(frame: localBounds, controller: self)
        stage.autoresizingMask = [.width, .height]
        panel.contentView = stage

        panel.setFrame(targetFrame, display: true)
        panel.orderFrontRegardless()

        self.stagePanel = panel
        self.stageView = stage
        return stage
    }

    private func tearDownStagePanel() {
        for item in itemViews.values {
            item.removeFromSuperview()
        }
        itemViews.removeAll()
        lastPushedContents.removeAll()
        hoveredID = nil
        activeDragID = nil
        stagePanel?.orderOut(nil)
        stagePanel = nil
        stageView = nil
    }

    // MARK: Reconcile Store & Settings

    func reconcileBubbles() {
        let settings = settingsStore.settings
        guard settings.bubblesEnabled, settings.displayMode == .bubbles else {
            tearDownAllItems()
            return
        }

        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        let stage = ensureStagePanel(bounds: bounds, windowLevel: desiredWindowLevel(for: settings))

        let pinned = store.pinnedEntries
        let activeIDs = Set(pinned.map(\.id))
        for existingID in Array(itemViews.keys) where !activeIDs.contains(existingID) {
            removeBubbleItem(id: existingID)
        }

        stick.syncIdlePose(bounds: bounds)

        if pinned.isEmpty {
            updateCohesionAndStickOverlays(
                stage: stage,
                bounds: bounds,
                stageOrigin: stageOrigin,
                layout: StageCohesionLayout(),
                settings: settings
            )
            refreshHoverAndPassThrough()
            if stick.isAnimating || !popBursts.isEmpty {
                ensureSimulationRunning()
            } else {
                stopSimulationLoop()
            }
            return
        }

        let now = Date()
        lastDeadlineSizeCheck = now

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for (index, entry) in pinned.enumerated() {
            let diameter = BubbleSizing.diameter(for: entry, settings: settings, now: now)
            let radius = diameter * 0.5
            let resolvedColor = entry.bubbleHex(fallback: settings.defaultColorHex)

            if let item = itemViews[entry.id], var body = world.body(id: entry.id) {
                if abs(body.radius - radius) > 0.25 {
                    body.radius = radius
                    body.position = clampCenter(body.position, radius: radius, bounds: bounds)
                    body.restingFrames = 0
                    world.upsert(body)
                } else {
                    let clamped = clampCenter(body.position, radius: radius, bounds: bounds)
                    if clamped != body.position {
                        body.position = clamped
                        world.upsert(body)
                    }
                }
                let size = BubbleMetrics.panelDimension(for: diameter)
                let origin = itemOrigin(center: body.position, diameter: diameter, stageOrigin: stageOrigin)
                item.frame = NSRect(origin: origin, size: NSSize(width: size, height: size))
                pushVisualState(for: entry, body: body, diameter: diameter, colorHex: resolvedColor, settings: settings)
            } else {
                spawnBubbleItem(
                    in: stage,
                    for: entry,
                    orderIndex: index,
                    diameter: diameter,
                    colorHex: resolvedColor,
                    settings: settings,
                    bounds: bounds,
                    stageOrigin: stageOrigin
                )
            }
        }

        CATransaction.commit()

        let colorsByID = Dictionary(
            uniqueKeysWithValues: pinned.map { ($0.id, $0.bubbleHex(fallback: settings.defaultColorHex)) }
        )
        let visualScalesByID = itemViews.mapValues(\.currentVisualScale)
        let layout = BubbleCohesionGeometry.computeLayout(
            bodies: world.bodies,
            colorsByID: colorsByID,
            visualScalesByID: visualScalesByID,
            bounds: bounds,
            cohesionEnabled: settings.edgeCohesionEnabled
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, item) in itemViews {
            item.applyCohesionContour(clipPlanes: layout.bubblesByID[id]?.clipPlanes ?? [])
        }
        CATransaction.commit()
        updateCohesionAndStickOverlays(
            stage: stage,
            bounds: bounds,
            stageOrigin: stageOrigin,
            layout: layout,
            settings: settings
        )

        world.wakeAll()
        refreshHoverAndPassThrough()
        ensureSimulationRunning()
    }

    /// Tidies all active desktop bubbles into a clean top-right cascade.
    func arrangeBubblesNeatly() {
        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        var placed: [BubbleBody] = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for (idx, entry) in store.pinnedEntries.enumerated() {
            guard var body = world.body(id: entry.id) else { continue }
            let pos = BubblePhysicsWorld.restingPosition(
                index: idx,
                radius: body.radius,
                bounds: bounds,
                existing: placed
            )
            body.position = pos
            body.velocity = .zero
            body.adheredEdge = nil
            body.squish = 0
            body.impactSquish = 0
            body.bounceCooldown = 0
            body.restingFrames = 0
            world.upsert(body)
            previousPositionsByID[entry.id] = pos
            placed.append(body)
            savedCenters[entry.id] = pos
            if let item = itemViews[entry.id] {
                item.frame.origin = itemOrigin(center: pos, diameter: body.radius * 2, stageOrigin: stageOrigin)
            }
            pushVisualState(
                for: entry,
                body: body,
                diameter: body.radius * 2,
                colorHex: entry.bubbleHex(fallback: settingsStore.settings.defaultColorHex),
                settings: settingsStore.settings
            )
        }

        CATransaction.commit()
        Self.persistCenters(savedCenters)
        refreshHoverAndPassThrough()
        ensureSimulationRunning()
    }

    private func spawnBubbleItem(
        in stage: BubbleStageView,
        for entry: Entry,
        orderIndex: Int,
        diameter: CGFloat,
        colorHex: String,
        settings: BubbleSettings,
        bounds: CGRect,
        stageOrigin: CGPoint
    ) {
        let radius = diameter * 0.5
        let initialCenter: CGPoint
        if let saved = savedCenters[entry.id] {
            initialCenter = clampCenter(saved, radius: radius, bounds: bounds)
        } else {
            initialCenter = BubblePhysicsWorld.restingPosition(
                index: orderIndex,
                radius: radius,
                bounds: bounds,
                existing: world.bodies
            )
        }

        let body = BubbleBody(id: entry.id, position: initialCenter, radius: radius)
        world.upsert(body)

        let initialState = BubbleRenderState(
            entry: entry,
            colorHex: colorHex,
            opacity: settings.opacity,
            diameter: diameter,
            adheredEdge: nil,
            squish: 0,
            impactSquish: 0,
            impactAngle: 0,
            isDragging: false,
            isHovered: false
        )

        let item = BubbleItemView(state: initialState, entryID: entry.id)
        item.frame.origin = itemOrigin(center: initialCenter, diameter: diameter, stageOrigin: stageOrigin)
        stage.bubblesContainerView.addSubview(item)

        itemViews[entry.id] = item
        lastPushedContents[entry.id] = BubbleContentState(from: initialState)
        savedCenters[entry.id] = initialCenter
    }

    private func removeBubbleItem(id: String) {
        if let body = world.body(id: id) {
            savedCenters[id] = body.position
            Self.persistCenters(savedCenters)
        }
        itemViews[id]?.removeFromSuperview()
        itemViews[id] = nil
        lastPushedContents[id] = nil
        if hoveredID == id { hoveredID = nil }
        if activeDragID == id { activeDragID = nil }
        world.removeBody(id: id)
    }

    private func tearDownAllItems() {
        for id in Array(itemViews.keys) {
            removeBubbleItem(id: id)
        }
        popBursts.removeAll()
        stick = WoodenStickModel()
        isHoveringStick = false
        stopSimulationLoop()
        tearDownStagePanel()
        Self.persistCenters(savedCenters)
    }

    private func pushVisualState(
        for entry: Entry,
        body: BubbleBody,
        diameter: CGFloat,
        colorHex: String,
        settings: BubbleSettings
    ) {
        let isHovered = (hoveredID == entry.id)
        let renderState = BubbleRenderState(
            entry: entry,
            colorHex: colorHex,
            opacity: settings.opacity,
            diameter: diameter,
            adheredEdge: body.adheredEdge,
            squish: body.squish,
            impactSquish: body.impactSquish,
            impactAngle: body.impactAngle,
            isDragging: body.isDragging,
            isHovered: isHovered
        )

        if let item = itemViews[entry.id] {
            let contentState = BubbleContentState(from: renderState)
            if lastPushedContents[entry.id] != contentState {
                lastPushedContents[entry.id] = contentState
                item.applyContent(state: renderState)
            }
            let cursorPt: CGPoint? = (isHovered || body.isDragging) ? cursorLocationProvider() : nil
            let shift = Self.lightShiftVector(
                for: body,
                isHovered: isHovered,
                cursor: cursorPt,
                gravity: tiltProvider.liveGravityVector
            )
            item.applyPhysicsDeformation(
                adheredEdge: body.adheredEdge,
                squish: body.squish,
                impactSquish: body.impactSquish,
                impactAngle: body.impactAngle,
                isDragging: body.isDragging,
                isHovered: isHovered,
                lightShift: shift
            )
        }
    }

    // MARK: Dynamic Mouse Pass-Through & Cursor Monitors

    private func installMouseMonitors() {
        guard globalMouseMonitor == nil, localMouseMonitor == nil else { return }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshHoverAndPassThrough()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.refreshHoverAndPassThrough()
            return event
        }
    }

    private func removeMouseMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    func isPointOnWoodenStick(stagePoint: NSPoint) -> Bool {
        guard let panel = stagePanel else { return false }
        let screenPt = CGPoint(
            x: stagePoint.x + panel.frame.origin.x,
            y: stagePoint.y + panel.frame.origin.y
        )
        return stick.contains(screenPoint: screenPt, in: desktopBounds)
    }

    func refreshHoverAndPassThrough() {
        guard let panel = stagePanel, let stage = stageView else { return }

        if activeDragID != nil || stick.isCharging {
            if panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = false
            }
            if let dragID = activeDragID {
                updateHoveredID(dragID)
            }
            return
        }

        let bounds = desktopBounds
        let screenCursor = cursorLocationProvider()
        let onStick = stick.contains(screenPoint: screenCursor, in: bounds)
        if isHoveringStick != onStick {
            isHoveringStick = onStick
            updateStickOverlay(stage: stage, bounds: bounds, stageOrigin: stageFrame(for: bounds).origin)
            if !onStick && hoveredID == nil {
                NSCursor.arrow.set()
            }
        }

        if onStick {
            if panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = false
            }
            updateHoveredID(nil)
            NSCursor.pointingHand.set()
            return
        }

        let stagePoint = stage.convert(
            NSPoint(x: screenCursor.x - panel.frame.origin.x, y: screenCursor.y - panel.frame.origin.y),
            from: nil
        )
        let hit = stage.topBubbleItem(at: stagePoint)
        let shouldIgnore = (hit == nil)
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
        updateHoveredID(hit?.entryID)
    }

    private func updateHoveredID(_ newHoveredID: String?) {
        guard hoveredID != newHoveredID else { return }
        let oldID = hoveredID
        hoveredID = newHoveredID

        if activeDragID == nil && !stick.isCharging && !isHoveringStick {
            if newHoveredID != nil {
                NSCursor.openHand.set()
            } else if oldID != nil {
                NSCursor.arrow.set()
            }
        }

        let settings = settingsStore.settings
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in [oldID, newHoveredID].compactMap({ $0 }) {
            guard let body = world.body(id: id),
                  let entry = store.entries.first(where: { $0.id == id }) else { continue }
            pushVisualState(
                for: entry,
                body: body,
                diameter: body.radius * 2,
                colorHex: entry.bubbleHex(fallback: settings.defaultColorHex),
                settings: settings
            )
        }
        CATransaction.commit()
    }

    // MARK: VSync CADisplayLink Simulation Loop (60–120 Hz ProMotion, Zero Idle CPU)

    func ensureSimulationRunning() {
        guard isRunning,
              settingsStore.settings.bubblesEnabled,
              settingsStore.settings.displayMode == .bubbles,
              (!itemViews.isEmpty || stick.isAnimating || !popBursts.isEmpty) else {
            stopSimulationLoop()
            return
        }
        guard displayLink == nil && fallbackTimer == nil else { return }

        lastStepTimestamp = nil
        physicsAccumulator = 0

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let link = screen.displayLink(target: self, selector: #selector(displayLinkTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            let timer = Timer(
                timeInterval: 1.0 / 60.0,
                target: self,
                selector: #selector(fallbackTimerTick),
                userInfo: nil,
                repeats: true
            )
            timer.tolerance = 0.002
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }

    private func stopSimulationLoop() {
        displayLink?.invalidate()
        displayLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        lastStepTimestamp = nil
        physicsAccumulator = 0
        previousPositionsByID.removeAll(keepingCapacity: true)
    }

    @objc private func displayLinkTick(_ link: CADisplayLink) {
        let now = link.timestamp > 0 ? link.timestamp : CACurrentMediaTime()
        let nominalDt: TimeInterval = (link.targetTimestamp > link.timestamp && link.timestamp > 0)
            ? min(max(link.targetTimestamp - link.timestamp, 1.0 / 240.0), 1.0 / 30.0)
            : Self.fixedPhysicsDt
        advanceSimulation(timestamp: now, nominalDt: nominalDt)
    }

    @objc private func fallbackTimerTick() {
        advanceSimulation(timestamp: CACurrentMediaTime(), nominalDt: 1.0 / 60.0)
    }

    private func advanceSimulation(timestamp: TimeInterval, nominalDt: TimeInterval) {
        guard isRunning, (!itemViews.isEmpty || stick.isAnimating || !popBursts.isEmpty) else {
            stopSimulationLoop()
            return
        }

        let frameDt: TimeInterval
        if let last = lastStepTimestamp {
            frameDt = min(max(timestamp - last, 0), 1.0 / 20.0)
        } else {
            frameDt = nominalDt
        }
        lastStepTimestamp = timestamp

        let now = Date()
        if !itemViews.isEmpty, now.timeIntervalSince(lastDeadlineSizeCheck) >= Self.deadlineRefreshInterval {
            lastDeadlineSizeCheck = now
            refreshDeadlineSizes(now: now)
        }

        let settings = settingsStore.settings
        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        let gravity = tiltProvider.liveGravityVector

        // Sample freshest cursor position right before stepping physics so drag + meniscus stay frame-locked
        if let dragID = activeDragID, let dragBody = world.body(id: dragID), dragBody.isDragging {
            let cursor = cursorLocationProvider()
            let rawCenter = CGPoint(
                x: cursor.x + dragGrabOffset.width,
                y: cursor.y + dragGrabOffset.height
            )
            let clampedCenter = clampCenter(rawCenter, radius: dragBody.radius, bounds: bounds)
            dragAccumulatedTravel += hypot(clampedCenter.x - dragBody.position.x, clampedCenter.y - dragBody.position.y)
            world.drag(id: dragID, to: clampedCenter, time: CACurrentMediaTime())
        }

        if !world.bodies.isEmpty {
            physicsAccumulator = min(physicsAccumulator + frameDt, Self.fixedPhysicsDt * 4.0)
            while physicsAccumulator >= Self.fixedPhysicsDt {
                for body in world.bodies {
                    previousPositionsByID[body.id] = body.position
                }
                world.step(dt: Self.fixedPhysicsDt, bounds: bounds, settings: settings, gravity: gravity)
                physicsAccumulator -= Self.fixedPhysicsDt
            }
        } else {
            physicsAccumulator = 0
        }

        let isSettlingIdle = world.isIdle(settings: settings, gravity: gravity)
        let alpha: CGFloat = isSettlingIdle ? 1.0 : CGFloat(min(max(physicsAccumulator / Self.fixedPhysicsDt, 0), 1))

        var renderCenters: [String: CGPoint] = [:]
        var colorsByID: [String: String] = [:]
        var visualScalesByID: [String: CGFloat] = [:]
        let entryByID = Dictionary(uniqueKeysWithValues: store.entries.map { ($0.id, $0) })

        for (id, item) in itemViews {
            guard let body = world.body(id: id) else { continue }
            let renderCenter: CGPoint
            if body.isDragging || isSettlingIdle {
                renderCenter = body.position
            } else if let prev = previousPositionsByID[id] {
                renderCenter = CGPoint(
                    x: prev.x + (body.position.x - prev.x) * alpha,
                    y: prev.y + (body.position.y - prev.y) * alpha
                )
            } else {
                renderCenter = body.position
            }
            renderCenters[id] = renderCenter
            colorsByID[id] = entryByID[id]?.bubbleHex(fallback: settings.defaultColorHex) ?? settings.defaultColorHex
            visualScalesByID[id] = item.stepVisualScale(
                isDragging: body.isDragging,
                isHovered: hoveredID == id,
                dt: CGFloat(frameDt)
            )
        }

        let cohesionLayout = BubbleCohesionGeometry.computeLayout(
            bodies: world.bodies,
            renderCenters: renderCenters,
            colorsByID: colorsByID,
            visualScalesByID: visualScalesByID,
            bounds: bounds,
            cohesionEnabled: settings.edgeCohesionEnabled
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let activeCursor: CGPoint? = (activeDragID != nil || hoveredID != nil) ? cursorLocationProvider() : nil

        for (id, item) in itemViews {
            guard let body = world.body(id: id) else { continue }
            let visualLayout = cohesionLayout.bubblesByID[id]
            let displayCenter = visualLayout?.visualCenter ?? (renderCenters[id] ?? body.position)
            let diameter = body.radius * 2.0
            let expectedSize = BubbleMetrics.panelDimension(for: diameter)
            let expectedOrigin = itemOrigin(center: displayCenter, diameter: diameter, stageOrigin: stageOrigin)

            if abs(item.frame.width - expectedSize) > 0.1 {
                item.frame = NSRect(origin: expectedOrigin, size: NSSize(width: expectedSize, height: expectedSize))
            } else if abs(item.frame.origin.x - expectedOrigin.x) > 0.01
                        || abs(item.frame.origin.y - expectedOrigin.y) > 0.01 {
                item.setFrameOrigin(expectedOrigin)
            }

            let isHovered = (hoveredID == id)
            let shift = isSettlingIdle && !isHovered && !body.isDragging
                ? .zero
                : Self.lightShiftVector(
                    for: body,
                    isHovered: isHovered,
                    cursor: (isHovered || body.isDragging) ? activeCursor : nil,
                    gravity: gravity
                )

            item.applyCohesionContour(clipPlanes: visualLayout?.clipPlanes ?? [])
            item.applyPhysicsDeformation(
                adheredEdge: body.adheredEdge,
                squish: body.squish,
                impactSquish: body.impactSquish,
                impactAngle: body.impactAngle,
                isDragging: body.isDragging,
                isHovered: isHovered,
                meniscusStretch: visualLayout?.stretchVector ?? .zero,
                lightShift: shift,
                stepScale: false,
                dt: CGFloat(frameDt)
            )
        }

        CATransaction.commit()

        // Step wooden stick & pop bursts
        let stickEvent = stick.step(
            dt: frameDt,
            now: CACurrentMediaTime(),
            bounds: bounds,
            bodies: world.bodies
        )
        switch stickEvent {
        case .none:
            break
        case .armed:
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        case .pierced(let entryID, _, let impactDirection):
            if let piercedBody = world.body(id: entryID) {
                let popCenter = cohesionLayout.bubblesByID[entryID]?.visualCenter ?? piercedBody.position
                let popColor = colorsByID[entryID] ?? settings.defaultColorHex
                popBursts.append(
                    BubblePopBurst(
                        center: popCenter,
                        radius: piercedBody.radius,
                        colorHex: popColor,
                        impactDirection: impactDirection,
                        seed: entryID.hashValue ^ Int(timestamp * 1000)
                    )
                )

                // Outward shockwave ripple onto nearby bubbles
                let shockRadius = piercedBody.radius * 3.5
                for neighbor in world.bodies where neighbor.id != entryID && !neighbor.isDragging {
                    let dx = neighbor.position.x - popCenter.x
                    let dy = neighbor.position.y - popCenter.y
                    let dist = hypot(dx, dy)
                    if dist > 1e-3 && dist < shockRadius {
                        let falloff = 1.0 - (dist / shockRadius)
                        let nx = dx / dist
                        let ny = dy / dist
                        var updated = neighbor
                        let impulse = 220.0 * falloff
                        updated.velocity.dx += nx * impulse
                        updated.velocity.dy += ny * impulse
                        updated.impactSquish = max(updated.impactSquish, 0.35 * falloff)
                        updated.impactAngle = atan2(ny, nx)
                        updated.restingFrames = 0
                        world.upsert(updated)
                    }
                }
            }
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            if let entry = store.entries.first(where: { $0.id == entryID }), !entry.done {
                store.toggle(entryID)
            }
        }

        for idx in popBursts.indices {
            popBursts[idx].step(dt: frameDt)
        }
        popBursts.removeAll(where: \.isFinished)

        if let stage = stageView {
            updateCohesionAndStickOverlays(
                stage: stage,
                bounds: bounds,
                stageOrigin: stageOrigin,
                layout: cohesionLayout,
                settings: settings
            )
        }

        if let panel = stagePanel {
            if activeDragID != nil || stick.isCharging || hoveredID != nil || isHoveringStick || panel.frame.contains(cursorLocationProvider()) {
                refreshHoverAndPassThrough()
            }
        }

        if isSettlingIdle && !stick.isAnimating && popBursts.isEmpty {
            stopSimulationLoop()
            snapshotAllCenters()
        }
    }

    private func updateCohesionAndStickOverlays(
        stage: BubbleStageView,
        bounds: CGRect,
        stageOrigin: CGPoint,
        layout: StageCohesionLayout,
        settings: BubbleSettings
    ) {
        let desktopRectInStage = CGRect(
            x: bounds.minX - stageOrigin.x,
            y: bounds.minY - stageOrigin.y,
            width: bounds.width,
            height: bounds.height
        )
        let cohesionView = stage.cohesionOverlayView
        let cohesionChanged = cohesionView.layout != layout
            || cohesionView.popBursts != popBursts
            || cohesionView.stageOrigin != stageOrigin
            || cohesionView.stageDesktopRect != desktopRectInStage
            || cohesionView.glassOpacity != settings.opacity
        if cohesionChanged {
            cohesionView.stageOrigin = stageOrigin
            cohesionView.stageDesktopRect = desktopRectInStage
            cohesionView.layout = layout
            cohesionView.glassOpacity = settings.opacity
            cohesionView.popBursts = popBursts
            cohesionView.reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            cohesionView.invalidateChangedRegions()
        }

        updateStickOverlay(stage: stage, bounds: bounds, stageOrigin: stageOrigin)
    }

    private func updateStickOverlay(stage: BubbleStageView, bounds: CGRect, stageOrigin: CGPoint) {
        let stickView = stage.stickOverlayView
        let targetRadius = stick.lockedTargetID.flatMap { world.body(id: $0)?.radius }
        let needsRedraw = stickView.stick != stick
            || stickView.stageOrigin != stageOrigin
            || stickView.isHovered != isHoveringStick
            || stickView.targetRadius != targetRadius
            || (stick.isCharging && stick.isArmed)
        if needsRedraw {
            stickView.stick = stick
            stickView.stageOrigin = stageOrigin
            stickView.isHovered = isHoveringStick
            stickView.targetRadius = targetRadius
            stickView.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            stickView.needsDisplay = true
        }
        _ = bounds
    }

    private func refreshDeadlineSizes(now: Date) {
        let settings = settingsStore.settings
        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        for entry in store.pinnedEntries {
            guard var body = world.body(id: entry.id) else { continue }
            let newDiameter = BubbleSizing.diameter(for: entry, settings: settings, now: now)
            let newRadius = newDiameter * 0.5
            guard abs(newRadius - body.radius) > 0.25 else { continue }
            body.radius = newRadius
            body.position = clampCenter(body.position, radius: newRadius, bounds: bounds)
            world.upsert(body)
            if let item = itemViews[entry.id] {
                let size = BubbleMetrics.panelDimension(for: newDiameter)
                let origin = itemOrigin(center: body.position, diameter: newDiameter, stageOrigin: stageOrigin)
                item.frame = NSRect(origin: origin, size: NSSize(width: size, height: size))
            }
        }
    }

    @objc private func handleScreenParametersChanged() {
        let wasRunning = displayLink != nil || fallbackTimer != nil
        stopSimulationLoop()
        world.wakeAll()
        reconcileBubbles()
        if wasRunning {
            ensureSimulationRunning()
        }
    }

    @objc private func handleArrangeRequested() {
        guard settingsStore.settings.bubblesEnabled,
              settingsStore.settings.displayMode == .bubbles else { return }
        arrangeBubblesNeatly()
    }

    // MARK: Mouse Interactions

    func handleMouseDown(entryID: String, event: NSEvent) {
        guard let body = world.body(id: entryID) else { return }
        activeDragID = entryID
        if let panel = stagePanel, panel.ignoresMouseEvents {
            panel.ignoresMouseEvents = false
        }
        NSCursor.closedHand.set()

        let cursor = cursorLocationProvider()
        dragGrabOffset = CGSize(
            width: body.position.x - cursor.x,
            height: body.position.y - cursor.y
        )
        dragAccumulatedTravel = 0
        world.beginDrag(id: entryID, at: body.position, time: CACurrentMediaTime())

        if let updatedBody = world.body(id: entryID),
           let entry = store.entries.first(where: { $0.id == entryID }) {
            let settings = settingsStore.settings
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pushVisualState(
                for: entry,
                body: updatedBody,
                diameter: updatedBody.radius * 2,
                colorHex: entry.bubbleHex(fallback: settings.defaultColorHex),
                settings: settings
            )
            CATransaction.commit()
        }
        ensureSimulationRunning()
    }

    func handleMouseDragged(event: NSEvent) {
        guard let entryID = activeDragID,
              let body = world.body(id: entryID),
              body.isDragging else { return }

        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        let cursor = cursorLocationProvider()
        let rawCenter = CGPoint(
            x: cursor.x + dragGrabOffset.width,
            y: cursor.y + dragGrabOffset.height
        )
        let clampedCenter = clampCenter(rawCenter, radius: body.radius, bounds: bounds)
        dragAccumulatedTravel += hypot(clampedCenter.x - body.position.x, clampedCenter.y - body.position.y)

        world.drag(id: entryID, to: clampedCenter, time: CACurrentMediaTime())

        // Keep frame updates atomic with cohesion contours inside the VSync displayLink loop;
        // only fall back to direct positioning when no loop is active (e.g. headless unit tests).
        if displayLink == nil && fallbackTimer == nil, let item = itemViews[entryID] {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            item.frame.origin = itemOrigin(center: clampedCenter, diameter: body.radius * 2, stageOrigin: stageOrigin)
            CATransaction.commit()
        }
        ensureSimulationRunning()
    }

    func handleMouseUp(event: NSEvent) {
        guard let entryID = activeDragID,
              let body = world.body(id: entryID),
              body.isDragging else {
            activeDragID = nil
            refreshHoverAndPassThrough()
            return
        }

        let now = CACurrentMediaTime()
        world.endDrag(id: entryID, time: now)
        activeDragID = nil

        if event.clickCount >= 2 && dragAccumulatedTravel < 6.0 {
            var stationary = world.body(id: entryID) ?? body
            stationary.velocity = .zero
            stationary.isDragging = false
            world.upsert(stationary)
            refreshHoverAndPassThrough()
            openEntryInMemo(entryID)
            ensureSimulationRunning()
            return
        }

        if let postBody = world.body(id: entryID) {
            savedCenters[entryID] = postBody.position
            Self.persistCenters(savedCenters)
            if let entry = store.entries.first(where: { $0.id == entryID }) {
                let settings = settingsStore.settings
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                pushVisualState(
                    for: entry,
                    body: postBody,
                    diameter: postBody.radius * 2,
                    colorHex: entry.bubbleHex(fallback: settings.defaultColorHex),
                    settings: settings
                )
                CATransaction.commit()
            }
        }

        refreshHoverAndPassThrough()
        ensureSimulationRunning()
    }

    // MARK: Wooden Stick Mouse Interactions

    func handleStickMouseDown(event: NSEvent) {
        if let panel = stagePanel, panel.ignoresMouseEvents {
            panel.ignoresMouseEvents = false
        }
        NSCursor.closedHand.set()
        let bounds = desktopBounds
        stick.beginHold(
            at: cursorLocationProvider(),
            time: CACurrentMediaTime(),
            bounds: bounds,
            bodies: world.bodies
        )
        if let stage = stageView {
            updateStickOverlay(stage: stage, bounds: bounds, stageOrigin: stageFrame(for: bounds).origin)
        }
        ensureSimulationRunning()
    }

    func handleStickMouseDragged(event: NSEvent) {
        guard stick.isCharging else { return }
        let bounds = desktopBounds
        stick.updateHold(
            cursor: cursorLocationProvider(),
            time: CACurrentMediaTime(),
            bounds: bounds,
            bodies: world.bodies
        )
        if let stage = stageView {
            updateStickOverlay(stage: stage, bounds: bounds, stageOrigin: stageFrame(for: bounds).origin)
        }
        ensureSimulationRunning()
    }

    func handleStickMouseUp(event: NSEvent) {
        guard stick.isCharging else {
            refreshHoverAndPassThrough()
            return
        }
        let bounds = desktopBounds
        let launched = stick.endHold(
            time: CACurrentMediaTime(),
            bounds: bounds,
            bodies: world.bodies
        )
        if launched {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        if let stage = stageView {
            updateStickOverlay(stage: stage, bounds: bounds, stageOrigin: stageFrame(for: bounds).origin)
        }
        refreshHoverAndPassThrough()
        ensureSimulationRunning()
    }

    // MARK: Context Menu & Memo Actions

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

    func openBubbleSettings() {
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
            !(win is BubbleStagePanel) && !(win is StickyNotePanel) && win.canBecomeMain && (win.isVisible || win.isMiniaturized)
        }
    }

    private func activateMainMemoWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where !(window is BubbleStagePanel) && !(window is StickyNotePanel) && window.canBecomeMain {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func presentContextMenu(entryID: String, event: NSEvent) {
        guard let entry = store.entries.first(where: { $0.id == entryID }),
              let hostView = stageView else { return }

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

        let colorSubmenu = NSMenu()
        let normalizedOverride = BubbleColor.normalize(entry.bubbleColorHex)
        for swatch in BubbleColor.swatches {
            let item = NSMenuItem(
                title: swatch.name,
                action: #selector(menuPickColor(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = [entryID, swatch.hex]
            item.image = Self.makeSwatchIcon(hex: swatch.hex)
            item.state = (normalizedOverride == swatch.hex) ? .on : .off
            colorSubmenu.addItem(item)
        }
        colorSubmenu.addItem(.separator())
        let defaultColorItem = NSMenuItem(
            title: "Use Default Color",
            action: #selector(menuPickColor(_:)),
            keyEquivalent: ""
        )
        defaultColorItem.target = self
        defaultColorItem.representedObject = [entryID, ""]
        defaultColorItem.state = (normalizedOverride == nil) ? .on : .off
        colorSubmenu.addItem(defaultColorItem)

        let colorMenuRoot = NSMenuItem(title: "Bubble Color", action: nil, keyEquivalent: "")
        colorMenuRoot.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
        colorMenuRoot.submenu = colorSubmenu
        menu.addItem(colorMenuRoot)

        let floatItem = NSMenuItem(
            title: "Float Above Windows",
            action: #selector(menuToggleFloatAboveWindows(_:)),
            keyEquivalent: ""
        )
        floatItem.target = self
        floatItem.state = settingsStore.settings.floatAboveWindows ? .on : .off
        menu.addItem(floatItem)

        let switchToStickiesItem = NSMenuItem(
            title: "Switch to Desktop Stickies",
            action: #selector(menuSwitchToStickies(_:)),
            keyEquivalent: ""
        )
        switchToStickiesItem.target = self
        switchToStickiesItem.image = NSImage(systemSymbolName: "square.text.square", accessibilityDescription: nil)
        menu.addItem(switchToStickiesItem)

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
            title: "Desktop Bubbles Settings…",
            action: #selector(menuOpenBubbleSettings(_:)),
            keyEquivalent: ""
        )
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        NSMenu.popUpContextMenu(menu, with: event, for: hostView)
        refreshHoverAndPassThrough()
    }

    @objc private func menuToggleComplete(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.toggle(id)
    }

    @objc private func menuEditEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        openEntryInMemo(id)
    }

    @objc private func menuPickColor(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        store.setBubbleColor(pair[0], hex: pair[1].isEmpty ? nil : pair[1])
    }

    @objc private func menuToggleFloatAboveWindows(_ sender: NSMenuItem) {
        settingsStore.update { $0.floatAboveWindows.toggle() }
    }

    @objc private func menuSwitchToStickies(_ sender: NSMenuItem) {
        settingsStore.update { $0.displayMode = .stickies }
    }

    @objc private func menuUnpinEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.togglePin(id)
    }

    @objc private func menuOpenBubbleSettings(_ sender: NSMenuItem) {
        openBubbleSettings()
    }

    // MARK: Position Persistence

    private func snapshotAllCenters() {
        for body in world.bodies {
            savedCenters[body.id] = body.position
        }
        Self.persistCenters(savedCenters)
    }

    private static func loadPersistedCenters() -> [String: CGPoint] {
        guard let dict = UserDefaults.standard.dictionary(forKey: savedPositionsDefaultsKey) else {
            return [:]
        }
        var output: [String: CGPoint] = [:]
        for (id, raw) in dict {
            if let coords = raw as? [Double], coords.count == 2,
               coords[0].isFinite, coords[1].isFinite {
                output[id] = CGPoint(x: coords[0], y: coords[1])
            }
        }
        return output
    }

    private static func persistCenters(_ centers: [String: CGPoint]) {
        let serialized = centers.mapValues { [Double($0.x), Double($0.y)] }
        UserDefaults.standard.set(serialized, forKey: savedPositionsDefaultsKey)
    }

    private static func lightShiftVector(
        for body: BubbleBody,
        isHovered: Bool,
        cursor: CGPoint?,
        gravity: CGVector
    ) -> CGVector {
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        if (isHovered || body.isDragging), let cursor {
            let r = max(body.radius, 1.0)
            dx += min(max((cursor.x - body.position.x) / r, -1.0), 1.0) * 0.62
            dy += min(max((cursor.y - body.position.y) / r, -1.0), 1.0) * 0.62
        }
        let speed = hypot(body.velocity.dx, body.velocity.dy)
        if speed > 4.0 || isHovered || body.isDragging {
            dx += body.velocity.dx / 560.0 + gravity.dx * 0.24
            dy += body.velocity.dy / 560.0 + gravity.dy * 0.24
        }
        let mag = hypot(dx, dy)
        if mag > 1.0 {
            dx /= mag
            dy /= mag
        }
        return CGVector(dx: dx, dy: dy)
    }

    private static func makeSwatchIcon(hex: String) -> NSImage {
        let size = NSSize(width: 13, height: 13)
        return NSImage(size: size, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 0.75, dy: 0.75)
            let path = NSBezierPath(ovalIn: insetRect)
            if BubbleColor.isClear(hex) {
                let gradient = NSGradient(colors: [
                    NSColor.white.withAlphaComponent(0.95),
                    NSColor(srgbRed: 0.82, green: 0.86, blue: 0.92, alpha: 0.75)
                ])
                gradient?.draw(in: path, angle: -45)
                NSColor(srgbRed: 0.55, green: 0.60, blue: 0.68, alpha: 0.65).setStroke()
            } else {
                BubbleColor.nsColor(hex).setFill()
                path.fill()
                NSColor.white.withAlphaComponent(0.65).setStroke()
            }
            path.lineWidth = 0.85
            path.stroke()
            return true
        }
    }
}
