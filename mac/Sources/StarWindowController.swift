import AppKit
import Combine
import QuartzCore
import SwiftUI

// MARK: - Full-Desktop Transparent Star Mode Stage Panel

final class StarStagePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

// MARK: - Star Stage View

final class StarStageView: NSView {
    weak var controller: StarDesktopController?
    let staticOverlayView: StarStaticOverlayView
    let trailsOverlayView: StarTrailsOverlayView
    let particleOverlayView: StarParticleOverlayView
    let interactiveOverlayView: StarInteractiveOverlayView
    let itemsContainerView: NSView
    private var trackingArea: NSTrackingArea?

    init(frame: NSRect, controller: StarDesktopController) {
        self.controller = controller
        let localBounds = NSRect(origin: .zero, size: frame.size)
        self.staticOverlayView = StarStaticOverlayView(frame: localBounds)
        self.trailsOverlayView = StarTrailsOverlayView(frame: localBounds)
        self.particleOverlayView = StarParticleOverlayView(frame: localBounds)
        self.interactiveOverlayView = StarInteractiveOverlayView(frame: localBounds)
        self.itemsContainerView = NSView(frame: localBounds)
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        staticOverlayView.autoresizingMask = [.width, .height]
        addSubview(staticOverlayView)

        trailsOverlayView.autoresizingMask = [.width, .height]
        addSubview(trailsOverlayView)

        particleOverlayView.autoresizingMask = [.width, .height]
        addSubview(particleOverlayView)

        interactiveOverlayView.autoresizingMask = [.width, .height]
        addSubview(interactiveOverlayView)

        itemsContainerView.wantsLayer = true
        itemsContainerView.layer?.backgroundColor = NSColor.clear.cgColor
        itemsContainerView.autoresizingMask = [.width, .height]
        addSubview(itemsContainerView)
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

    func topStarItem(at stagePoint: NSPoint) -> StarItemView? {
        for subview in itemsContainerView.subviews.reversed() {
            guard let item = subview as? StarItemView else { continue }
            let local = item.convert(stagePoint, from: self)
            if item.isPointInsideBody(local) {
                return item
            }
        }
        return nil
    }

    func elevateStarItem(_ item: StarItemView) {
        itemsContainerView.addSubview(item, positioned: .above, relativeTo: nil)
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.refreshHoverAndPassThrough()
    }

    override func mouseExited(with event: NSEvent) {
        controller?.refreshHoverAndPassThrough()
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if controller?.hitTestLaunchpadHandle(atStagePoint: local, modifiers: event.modifierFlags) == true {
            controller?.handleLaunchpadMouseDown(event: event)
            return
        }
        guard let hit = topStarItem(at: local) else {
            controller?.refreshHoverAndPassThrough()
            return
        }
        if event.modifierFlags.contains(.control) {
            controller?.presentContextMenu(entryID: hit.entryID, event: event)
            return
        }
        elevateStarItem(hit)
        controller?.handleMouseDown(entryID: hit.entryID, event: event)
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.handleMouseDragged(event: event)
    }

    override func mouseUp(with event: NSEvent) {
        controller?.handleMouseUp(event: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let hit = topStarItem(at: local) else { return }
        elevateStarItem(hit)
        controller?.presentContextMenu(entryID: hit.entryID, event: event)
    }
}

// MARK: - Star Mode Desktop Controller

@MainActor
final class StarDesktopController: NSObject, ObservableObject {
    private static let fixedPhysicsDt: TimeInterval = 1.0 / 120.0
    private static let deadlineRefreshInterval: TimeInterval = 60.0
    private static let stagePadding: CGFloat = 96.0

    private let store: PlannerStore
    private let settingsStore: BubbleSettingsStore

    private var stagePanel: StarStagePanel?
    private var stageView: StarStageView?
    private var itemViews: [String: StarItemView] = [:]
    private var lastPushedContents: [String: StarContentState] = [:]
    private var hoveredID: String?
    private var activeDragID: String?

    private static let savedSystemCentersKey = "Memo.StarMode.SystemCenters"
    private static let savedSlingshotLaunchPointKey = "Memo.StarMode.SlingshotLaunchPoint"

    private struct PredictedPathCacheKey: Equatable {
        let id: String
        let posX: Int
        let posY: Int
        let velX: Int
        let velY: Int
        let gravityQ: Int
        let wellsHash: Int
    }

    private struct RecommendedTrajectoryCacheKey: Equatable {
        let lpX: Int
        let lpY: Int
        let readyR: Int
        let gravityQ: Int
        let wellsHash: Int
        let boundsW: Int
        let boundsH: Int
    }

    private(set) var world = StarPhysicsWorld()
    private var hasInitializedOrbits = false
    private var lastAppliedSpacingScale: Double?
    private var lastAppliedMultiSystem: Bool?
    private var lastAppliedGrouping: StarSystemGrouping?
    private var lastAppliedSlingshotMode: Bool?
    private var savedSystemCenters: [String: CGPoint] = [:]
    private var savedSlingshotLaunchPoint: CGPoint?
    private var activeSystemDragID: String?
    private var lastSystemDragCursor: CGPoint = .zero
    private var isDraggingLaunchpad = false
    private var isHoveringLaunchpad = false
    private var launchpadDragOffset: CGSize = .zero
    private var lastDraggedCursor: CGPoint?
    private var lastTrailsRenderTime: TimeInterval = 0
    private var lastInteractiveRenderTime: TimeInterval = 0
    private var lastInteractiveWasNonEmpty: Bool = false
    private var cachedPredictedKey: PredictedPathCacheKey?
    private var cachedPredictedPath: [CGPoint] = []
    private var cachedRecommendedKey: RecommendedTrajectoryCacheKey?
    private var cachedRecommendedTrajectory: RecommendedSlingshotTrajectory?
    private var pendingHoverRefresh = false
    private var displayLink: CADisplayLink?
    private var fallbackTimer: Timer?
    private var lastStepTimestamp: TimeInterval?
    private var physicsAccumulator: TimeInterval = 0
    private var previousPositionsByID: [String: CGPoint] = [:]
    private var lastDeadlineCheck: Date = .distantPast
    private var cancellables: Set<AnyCancellable> = []

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?

    private var dragGrabOffset: CGSize = .zero
    private var dragAccumulatedTravel: CGFloat = 0
    private var dragStartTime: TimeInterval = 0
    private var dragStartCursor: CGPoint = .zero
    private var isRunning = false

    private var inspectedEntryID: String?
    private var detailCardPanel: BubbleDetailCardPanel?
    private var detailCardViewModel: BubbleDetailCardViewModel?
    private var detailCardHostingView: NSHostingView<BubbleDetailCardView>?
    private var cardDismissGlobalMonitor: Any?
    private var cardDismissLocalMonitor: Any?

    var openMainWindowHandler: (() -> Void)?
    var pendingFocusEntryID: String?
    var pendingOpenSettings: Bool = false
    var cursorLocationProvider: () -> CGPoint = { NSEvent.mouseLocation }

    init(store: PlannerStore, settingsStore: BubbleSettingsStore) {
        self.store = store
        self.settingsStore = settingsStore
        self.savedSystemCenters = Self.loadSavedSystemCenters()
        self.savedSlingshotLaunchPoint = Self.loadSavedSlingshotLaunchPoint()
        super.init()
    }

    deinit {
        displayLink?.invalidate()
        fallbackTimer?.invalidate()
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let cardDismissGlobalMonitor { NSEvent.removeMonitor(cardDismissGlobalMonitor) }
        if let cardDismissLocalMonitor { NSEvent.removeMonitor(cardDismissLocalMonitor) }
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true

        store.$entries
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconcileStars()
            }
            .store(in: &cancellables)

        settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconcileStars()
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
            selector: #selector(handleReorbitRequested),
            name: BubbleAppNotification.arrangeBubbles,
            object: nil
        )

        installMouseMonitors()
        reconcileStars()
    }

    func stop() {
        stopSimulationLoop()
        removeMouseMonitors()
        cancellables.removeAll()
        NotificationCenter.default.removeObserver(self)
        tearDownAllItems()
        isRunning = false
    }

    // MARK: Geometry & Panel Helpers

    var desktopBounds: CGRect {
        if let main = NSScreen.main { return main.visibleFrame }
        if let first = NSScreen.screens.first { return first.visibleFrame }
        return CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func stageFrame(for bounds: CGRect) -> NSRect {
        bounds.insetBy(dx: -Self.stagePadding, dy: -Self.stagePadding)
    }

    private func desiredWindowLevel(for settings: BubbleSettings) -> NSWindow.Level {
        if settings.floatAboveWindows { return .floating }
        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    private func itemOrigin(center: CGPoint, coreDiameter: CGFloat, stageOrigin: CGPoint) -> CGPoint {
        let dim = StarMetrics.panelDimension(for: coreDiameter)
        return CGPoint(
            x: (center.x - stageOrigin.x) - dim * 0.5,
            y: (center.y - stageOrigin.y) - dim * 0.5
        )
    }

    private func ensureStagePanel(bounds: CGRect, windowLevel: NSWindow.Level) -> StarStageView {
        let targetFrame = stageFrame(for: bounds)
        if let panel = stagePanel, let view = stageView {
            if panel.frame != targetFrame { panel.setFrame(targetFrame, display: true) }
            if panel.level != windowLevel { panel.level = windowLevel }
            if !panel.isVisible { panel.orderFrontRegardless() }
            return view
        }

        let panel = StarStagePanel(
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
        let stage = StarStageView(frame: localBounds, controller: self)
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
        activeSystemDragID = nil
        isDraggingLaunchpad = false
        isHoveringLaunchpad = false
        lastDraggedCursor = nil
        cachedPredictedKey = nil
        cachedPredictedPath = []
        cachedRecommendedKey = nil
        cachedRecommendedTrajectory = nil
        stagePanel?.orderOut(nil)
        stagePanel = nil
        stageView = nil
    }

    private func tearDownAllItems() {
        dismissDetailCard()
        stopSimulationLoop()
        world = StarPhysicsWorld()
        hasInitializedOrbits = false
        lastAppliedSpacingScale = nil
        lastAppliedMultiSystem = nil
        lastAppliedGrouping = nil
        lastAppliedSlingshotMode = nil
        tearDownStagePanel()
    }

    // MARK: Reconcile Store & Settings

    func reconcileStars() {
        let settings = settingsStore.settings
        guard settings.bubblesEnabled, settings.displayMode == .stars else {
            tearDownAllItems()
            return
        }

        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        let stage = ensureStagePanel(bounds: bounds, windowLevel: desiredWindowLevel(for: settings))

        let pinned = store.pinnedEntries
        let activeIDs = Set(pinned.map(\.id))

        var removedPrimary = false
        for existingID in Array(itemViews.keys) where !activeIDs.contains(existingID) {
            if world.body(id: existingID)?.isPrimary == true {
                removedPrimary = true
            }
            removeStarItem(id: existingID)
        }

        if pinned.isEmpty {
            hasInitializedOrbits = false
            updateOverlay(stage: stage, bounds: bounds, stageOrigin: stageOrigin, settings: settings)
            refreshHoverAndPassThrough()
            stopSimulationLoop()
            return
        }

        let now = Date()
        lastDeadlineCheck = now
        let clampedStar = settings.star.clamped
        let gravityScale = CGFloat(clampedStar.gravityScale)
        let spacingScale = CGFloat(clampedStar.orbitSpacingScale)
        let slingshotEnabled = clampedStar.slingshotModeEnabled
        let multiEnabled = !slingshotEnabled && clampedStar.multiSystemEnabled
        let grouping = clampedStar.systemGrouping

        // Partition pinned entries into either one unified system or isolated groups.
        var entryGroupByID: [String: (id: String, title: String)] = [:]
        var orderedGroupIDs: [String] = []
        var groupTitles: [String: String] = [:]
        var groupCounts: [String: Int] = [:]
        var groupMaxMass: [String: CGFloat] = [:]
        var groupAccent: [String: String] = [:]
        var groupMembershipChanged = false

        for entry in pinned {
            let group: (id: String, title: String)
            if multiEnabled {
                group = grouping.group(for: entry, now: now)
            } else {
                group = (StarPhysicsWorld.defaultSystemID, "")
            }
            entryGroupByID[entry.id] = group
            if groupCounts[group.id] == nil {
                orderedGroupIDs.append(group.id)
                groupTitles[group.id] = group.title
            }
            groupCounts[group.id, default: 0] += 1
            let m = CelestialMassResolver.resolvedMass(for: entry, now: now)
            let t = CelestialMassResolver.resolvedType(for: entry, now: now)
            if m > (groupMaxMass[group.id] ?? 0) {
                groupMaxMass[group.id] = m
                groupAccent[group.id] = t.accentHex
            }
            if let existingBody = world.body(id: entry.id), existingBody.systemID != group.id {
                groupMembershipChanged = true
            }
        }

        orderedGroupIDs.sort { a, b in
            let ma = groupMaxMass[a] ?? 0
            let mb = groupMaxMass[b] ?? 0
            if abs(ma - mb) > 1e-3 { return ma > mb }
            return (groupTitles[a] ?? a) < (groupTitles[b] ?? b)
        }

        let groupSpecs = orderedGroupIDs.map { gid in
            (
                id: gid,
                title: groupTitles[gid] ?? gid,
                count: groupCounts[gid] ?? 1,
                accentHex: groupAccent[gid] ?? "#FFD166"
            )
        }
        let regions = StarPhysicsWorld.computeSystemRegions(
            groupSpecs: groupSpecs,
            bounds: bounds,
            spacingScale: spacingScale,
            savedCenters: multiEnabled ? savedSystemCenters : [:]
        )
        let regionByID = Dictionary(uniqueKeysWithValues: regions.map { ($0.id, $0) })
        world.setSystems(regions)

        let slingshotChanged = (lastAppliedSlingshotMode != nil && lastAppliedSlingshotMode != slingshotEnabled)
        let modeChanged = slingshotChanged
            || (lastAppliedMultiSystem != nil && lastAppliedMultiSystem != multiEnabled)
            || (lastAppliedGrouping != nil && lastAppliedGrouping != grouping && multiEnabled)
        let spacingChanged = lastAppliedSpacingScale != nil && abs((lastAppliedSpacingScale ?? 1.0) - clampedStar.orbitSpacingScale) > 0.005
        var coreMembershipChanged = removedPrimary
        if !coreMembershipChanged && hasInitializedOrbits && !slingshotEnabled {
            for entry in pinned {
                let groupID = entryGroupByID[entry.id]?.id ?? StarPhysicsWorld.defaultSystemID
                let rawMass = CelestialMassResolver.resolvedMass(for: entry, now: now)
                let topRaw = groupMaxMass[groupID] ?? rawMass
                let qualifiesForCore = (rawMass / max(topRaw, 0.01)) >= 0.88
                if let existingBody = world.body(id: entry.id) {
                    if existingBody.systemID == groupID && existingBody.isPrimary != qualifiesForCore {
                        coreMembershipChanged = true
                        break
                    }
                } else if qualifiesForCore && world.bodies.contains(where: { $0.systemID == groupID }) {
                    coreMembershipChanged = true
                    break
                }
            }
        }
        let shouldArrangeAll = !hasInitializedOrbits || spacingChanged || modeChanged || groupMembershipChanged || coreMembershipChanged
        let bodyScaleFactor: CGFloat = (multiEnabled && regions.count >= 4) ? 0.84 : 1.0

        // Precompute per-group core mass stats for consistent mass updates without breaking multi-star symmetry.
        var groupTopCoreRaw: [String: CGFloat] = [:]
        var groupCoreCount: [String: Int] = [:]
        var groupCoreTotalMass: [String: CGFloat] = [:]
        var groupExistingSatCount: [String: Int] = [:]
        for b in world.bodies {
            if b.isPrimary {
                groupCoreCount[b.systemID, default: 0] += 1
                groupCoreTotalMass[b.systemID, default: 0] += b.mass
            } else {
                groupExistingSatCount[b.systemID, default: 0] += 1
            }
        }
        for entry in pinned {
            if let existingBody = world.body(id: entry.id), existingBody.isPrimary {
                let gID = entryGroupByID[entry.id]?.id ?? existingBody.systemID
                let rawMass = CelestialMassResolver.resolvedMass(for: entry, now: now)
                groupTopCoreRaw[gID] = max(groupTopCoreRaw[gID] ?? 0, rawMass)
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for entry in pinned {
            let group = entryGroupByID[entry.id] ?? (StarPhysicsWorld.defaultSystemID, "")
            let type = CelestialMassResolver.resolvedType(for: entry, now: now)
            let rawMass = CelestialMassResolver.resolvedMass(for: entry, now: now)
            let baseDiameter = CelestialMassResolver.resolvedDiameter(for: entry, settings: settings, now: now)
            let diameter = max(36.0, baseDiameter * bodyScaleFactor)
            let radius = diameter * 0.5

            if var body = world.body(id: entry.id), let item = itemViews[entry.id] {
                body.systemID = group.id
                body.rawMass = rawMass
                if !shouldArrangeAll && body.isPrimary {
                    if slingshotEnabled {
                        body.mass = min(max(rawMass * 4.5, 260.0), 540.0)
                    } else if body.coreCount >= 2 {
                        let topCoreRaw = groupTopCoreRaw[group.id] ?? rawMass
                        body.mass = max(topCoreRaw, 180.0)
                    } else if !multiEnabled && world.bodies.count == 1 {
                        body.mass = rawMass
                    } else {
                        body.mass = max(rawMass, 220.0)
                    }
                } else if !shouldArrangeAll && !multiEnabled && !slingshotEnabled && world.bodies.count == 1 {
                    body.mass = rawMass
                }
                body.radius = radius
                body.celestialType = type
                body.accentHex = type.accentHex
                world.upsert(body)

                let dim = StarMetrics.panelDimension(for: diameter)
                let origin = itemOrigin(center: body.position, coreDiameter: diameter, stageOrigin: stageOrigin)
                item.frame = NSRect(origin: origin, size: NSSize(width: dim, height: dim))
                pushVisualState(for: entry, type: type, diameter: diameter, body: body, settings: settings)
            } else {
                let spawnPos: CGPoint
                let spawnVel: CGVector
                let targetR: CGFloat
                let spawnMass: CGFloat
                let spawnCoreCount: Int
                if shouldArrangeAll {
                    spawnPos = regionByID[group.id]?.center ?? CGPoint(x: bounds.midX, y: bounds.midY)
                    spawnVel = .zero
                    targetR = 0
                    spawnMass = rawMass
                    spawnCoreCount = 1
                } else if slingshotEnabled {
                    spawnPos = world.resolvedSlingshotLaunchPoint(in: bounds)
                    spawnVel = .zero
                    targetR = 0
                    spawnMass = world.bodies.isEmpty ? rawMass : 0.25
                    spawnCoreCount = max(1, groupCoreCount[group.id] ?? 1)
                } else {
                    let existingCoreCount = max(1, groupCoreCount[group.id] ?? 1)
                    let existingCoreMass = groupCoreTotalMass[group.id] ?? max(rawMass, 220.0)
                    let existingSatCount = groupExistingSatCount[group.id] ?? 0
                    let factor: CGFloat = (existingCoreCount == 1) ? 0.008 : 0.006
                    spawnMass = world.bodies.contains(where: { $0.systemID == group.id })
                        ? max(0.15, existingCoreMass * factor * pow(0.72, CGFloat(existingSatCount)))
                        : rawMass
                    spawnCoreCount = existingCoreCount
                    groupExistingSatCount[group.id] = existingSatCount + 1

                    let s = StarPhysicsWorld.orbitalSpawnState(
                        systemID: group.id,
                        mass: spawnMass,
                        radius: radius,
                        existing: world.bodies,
                        regionCenter: regionByID[group.id]?.center,
                        bounds: bounds,
                        gravityScale: gravityScale
                    )
                    spawnPos = s.position
                    spawnVel = s.velocity
                    targetR = s.targetOrbitRadius
                }
                let body = StarBody(
                    id: entry.id,
                    systemID: group.id,
                    position: spawnPos,
                    velocity: spawnVel,
                    mass: spawnMass,
                    rawMass: rawMass,
                    targetOrbitRadius: targetR,
                    coreCount: spawnCoreCount,
                    radius: radius,
                    celestialType: type
                )
                world.upsert(body)
                if !shouldArrangeAll && slingshotEnabled {
                    world.stageNewSlingshotProjectile(id: entry.id, bounds: bounds)
                }
                let finalBody = world.body(id: entry.id) ?? body
                let content = makeContentState(for: entry, type: type, diameter: diameter, body: finalBody, settings: settings)
                let item = StarItemView(content: content, entryID: entry.id)
                item.frame.origin = itemOrigin(center: finalBody.position, coreDiameter: diameter, stageOrigin: stageOrigin)
                stage.itemsContainerView.addSubview(item)
                itemViews[entry.id] = item
                lastPushedContents[entry.id] = content
            }
        }

        if shouldArrangeAll {
            if slingshotEnabled {
                world.arrangeForSlingshot(
                    bounds: bounds,
                    gravityScale: gravityScale,
                    spacingScale: spacingScale,
                    savedLaunchPoint: savedSlingshotLaunchPoint
                )
            } else {
                world.arrangeInStableOrbits(bounds: bounds, gravityScale: gravityScale, spacingScale: spacingScale, enforceHierarchy: true)
            }
            cachedPredictedKey = nil
            cachedPredictedPath = []
            cachedRecommendedKey = nil
            cachedRecommendedTrajectory = nil
            hasInitializedOrbits = true
            lastAppliedSpacingScale = clampedStar.orbitSpacingScale
            lastAppliedMultiSystem = multiEnabled
            lastAppliedGrouping = grouping
            lastAppliedSlingshotMode = slingshotEnabled
            for body in world.bodies {
                if let item = itemViews[body.id] {
                    item.frame.origin = itemOrigin(center: body.position, coreDiameter: body.radius * 2, stageOrigin: stageOrigin)
                }
            }
        } else {
            lastAppliedMultiSystem = multiEnabled
            lastAppliedGrouping = grouping
            lastAppliedSlingshotMode = slingshotEnabled
        }

        CATransaction.commit()

        if !settings.star.collisionExplosionsEnabled {
            world.clearDisruptionsAndExplosions(bounds: bounds)
        }

        updateOverlay(stage: stage, bounds: bounds, stageOrigin: stageOrigin, settings: settings)
        syncDetailCardIfNeeded()
        refreshHoverAndPassThrough()
        ensureSimulationRunning()
    }

    func rearrangeStableOrbits() {
        dismissDetailCard()
        let settings = settingsStore.settings
        guard settings.bubblesEnabled, settings.displayMode == .stars, !world.bodies.isEmpty else { return }
        savedSystemCenters.removeAll()
        Self.persistSavedSystemCenters(savedSystemCenters)

        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        let clampedStar = settings.star.clamped
        let groupSpecs = world.systems.map { sys in
            (
                id: sys.id,
                title: sys.title,
                count: world.bodies.filter { $0.systemID == sys.id }.count,
                accentHex: sys.accentHex
            )
        }
        if clampedStar.slingshotModeEnabled {
            savedSlingshotLaunchPoint = nil
            Self.persistSavedSlingshotLaunchPoint(nil)
            world.arrangeForSlingshot(
                bounds: bounds,
                gravityScale: CGFloat(clampedStar.gravityScale),
                spacingScale: CGFloat(clampedStar.orbitSpacingScale),
                savedLaunchPoint: nil
            )
        } else {
            if !groupSpecs.isEmpty {
                let freshRegions = StarPhysicsWorld.computeSystemRegions(
                    groupSpecs: groupSpecs,
                    bounds: bounds,
                    spacingScale: CGFloat(clampedStar.orbitSpacingScale),
                    savedCenters: [:]
                )
                world.setSystems(freshRegions)
            }
            world.arrangeInStableOrbits(
                bounds: bounds,
                gravityScale: CGFloat(clampedStar.gravityScale),
                spacingScale: CGFloat(clampedStar.orbitSpacingScale),
                enforceHierarchy: true
            )
        }
        lastAppliedSpacingScale = clampedStar.orbitSpacingScale
        lastAppliedSlingshotMode = clampedStar.slingshotModeEnabled
        previousPositionsByID.removeAll(keepingCapacity: true)
        cachedPredictedKey = nil
        cachedPredictedPath = []
        cachedRecommendedKey = nil
        cachedRecommendedTrajectory = nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for body in world.bodies {
            if let item = itemViews[body.id] {
                item.frame.origin = itemOrigin(center: body.position, coreDiameter: body.radius * 2, stageOrigin: stageOrigin)
            }
        }
        CATransaction.commit()

        if let stage = stageView {
            updateOverlay(stage: stage, bounds: bounds, stageOrigin: stageOrigin, settings: settings)
        }
        ensureSimulationRunning()
    }

    private func removeStarItem(id: String) {
        if inspectedEntryID == id { dismissDetailCard() }
        itemViews[id]?.removeFromSuperview()
        itemViews[id] = nil
        lastPushedContents[id] = nil
        previousPositionsByID[id] = nil
        if hoveredID == id { hoveredID = nil }
        if activeDragID == id { activeDragID = nil }
        world.removeBody(id: id)
        if settingsStore.settings.star.slingshotModeEnabled {
            world.normalizeSlingshotQueue()
        }
    }

    private func makeContentState(
        for entry: Entry,
        type: CelestialBodyType,
        diameter: CGFloat,
        body: StarBody,
        settings: BubbleSettings
    ) -> StarContentState {
        StarContentState(
            entry: entry,
            celestialType: type,
            diameter: diameter,
            showClassLabel: settings.star.showCelestialClass,
            isHovered: hoveredID == entry.id,
            isDragging: body.isDragging,
            isSelected: inspectedEntryID == entry.id
        )
    }

    private func pushVisualState(
        for entry: Entry,
        type: CelestialBodyType,
        diameter: CGFloat,
        body: StarBody,
        settings: BubbleSettings
    ) {
        guard let item = itemViews[entry.id] else { return }
        let content = makeContentState(for: entry, type: type, diameter: diameter, body: body, settings: settings)
        if lastPushedContents[entry.id] != content {
            lastPushedContents[entry.id] = content
            item.applyContent(content)
        }
    }

    // MARK: Simulation Loop

    private func ensureSimulationRunning() {
        guard isRunning,
              settingsStore.settings.bubblesEnabled,
              settingsStore.settings.displayMode == .stars,
              !itemViews.isEmpty else {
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
        let settings = settingsStore.settings
        guard isRunning, settings.bubblesEnabled, settings.displayMode == .stars, !itemViews.isEmpty else {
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
        if now.timeIntervalSince(lastDeadlineCheck) >= Self.deadlineRefreshInterval {
            lastDeadlineCheck = now
            refreshMassesAndSizes(now: now, settings: settings)
        }

        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin

        if isDraggingLaunchpad {
            let cursor = cursorLocationProvider()
            let target = CGPoint(x: cursor.x + launchpadDragOffset.width, y: cursor.y + launchpadDragOffset.height)
            world.setSlingshotLaunchPoint(target, bounds: bounds, snapReadyBody: true)
        } else if let sysDragID = activeSystemDragID {
            let cursor = cursorLocationProvider()
            let totalCursorDist = hypot(cursor.x - dragStartCursor.x, cursor.y - dragStartCursor.y)
            if activeDragID != inspectedEntryID || totalCursorDist >= 5.0 {
                if inspectedEntryID != nil { dismissDetailCard() }
                let delta = CGVector(dx: cursor.x - lastSystemDragCursor.x, dy: cursor.y - lastSystemDragCursor.y)
                if abs(delta.dx) > 0.01 || abs(delta.dy) > 0.01 {
                    let applied = world.translateSystem(id: sysDragID, delta: delta, bounds: bounds)
                    dragAccumulatedTravel += hypot(applied.dx, applied.dy)
                    lastSystemDragCursor = cursor
                }
            }
        } else if let dragID = activeDragID, let dragBody = world.body(id: dragID), dragBody.isDragging {
            let cursor = cursorLocationProvider()
            let movedSinceLast = lastDraggedCursor.map { hypot(cursor.x - $0.x, cursor.y - $0.y) > 0.25 } ?? true
            if movedSinceLast {
                let cursorDist = hypot(cursor.x - dragStartCursor.x, cursor.y - dragStartCursor.y)
                if dragID != inspectedEntryID || cursorDist >= 5.0 {
                    if inspectedEntryID == dragID { dismissDetailCard() }
                    let rawCenter = CGPoint(x: cursor.x + dragGrabOffset.width, y: cursor.y + dragGrabOffset.height)
                    let clamped = clampCenter(rawCenter, radius: dragBody.radius, bounds: bounds)
                    dragAccumulatedTravel += hypot(clamped.x - dragBody.position.x, clamped.y - dragBody.position.y)
                    world.drag(id: dragID, to: clamped, time: CACurrentMediaTime())
                    lastDraggedCursor = cursor
                }
            }
        }

        physicsAccumulator = min(physicsAccumulator + frameDt, Self.fixedPhysicsDt * 4.0)
        while physicsAccumulator >= Self.fixedPhysicsDt {
            for body in world.bodies {
                previousPositionsByID[body.id] = body.position
            }
            world.step(dt: Self.fixedPhysicsDt, bounds: bounds, settings: settings.star)
            physicsAccumulator -= Self.fixedPhysicsDt
        }

        let alpha = CGFloat(min(max(physicsAccumulator / Self.fixedPhysicsDt, 0), 1))
        let slingshotEnabled = settings.star.slingshotModeEnabled
        let farBounds = bounds.insetBy(dx: -240, dy: -240)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for body in world.bodies {
            guard let item = itemViews[body.id] else { continue }
            let renderCenter: CGPoint
            if body.isDragging || body.isLocked {
                renderCenter = body.position
            } else if let prev = previousPositionsByID[body.id] {
                renderCenter = CGPoint(
                    x: prev.x + (body.position.x - prev.x) * alpha,
                    y: prev.y + (body.position.y - prev.y) * alpha
                )
            } else {
                renderCenter = body.position
            }
            let diameter = body.radius * 2.0
            let isFarOffScreen = slingshotEnabled && !farBounds.contains(renderCenter)
            if item.isHidden != isFarOffScreen {
                item.isHidden = isFarOffScreen
            }
            if !isFarOffScreen {
                let origin = itemOrigin(center: renderCenter, coreDiameter: diameter, stageOrigin: stageOrigin)
                if abs(item.frame.origin.x - origin.x) > 0.01 || abs(item.frame.origin.y - origin.y) > 0.01 {
                    item.setFrameOrigin(origin)
                }
                let baseScale: CGFloat
                let targetAlpha: CGFloat
                let tidalStretch: CGFloat
                let tidalAngle: CGFloat
                switch body.disruptionPhase {
                case .streaming:
                    item.isInteractive = false
                    baseScale = 0.18
                    targetAlpha = 0.0
                    tidalStretch = 0.0
                    tidalAngle = 0.0
                case .accreting(let elapsed, _):
                    item.isInteractive = true
                    let p = min(max(CGFloat(elapsed / max(StarPhysicsTuning.disruptionAccreteDuration, 0.01)), 0.0), 1.0)
                    baseScale = 0.25 + 0.75 * p
                    targetAlpha = p * p
                    tidalStretch = 0.0
                    tidalAngle = 0.0
                case .intact:
                    item.isInteractive = true
                    switch body.slingshotState {
                    case .queued where slingshotEnabled && !body.isDragging:
                        baseScale = StarPhysicsTuning.slingshotQueueScale
                        targetAlpha = 0.88
                    case .returning where slingshotEnabled && !body.isDragging:
                        baseScale = StarPhysicsTuning.slingshotQueueScale
                        targetAlpha = 0.90
                    default:
                        baseScale = 1.0
                        targetAlpha = 1.0
                    }
                    tidalStretch = 0.0
                    tidalAngle = 0.0
                }
                item.stepVisualTransform(
                    baseScale: baseScale,
                    targetAlpha: targetAlpha,
                    isDragging: body.isDragging,
                    isHovered: hoveredID == body.id,
                    dt: CGFloat(frameDt),
                    tidalStretch: tidalStretch,
                    tidalAngle: tidalAngle
                )
            }
        }
        CATransaction.commit()

        if let stage = stageView {
            updateOverlay(stage: stage, bounds: bounds, stageOrigin: stageOrigin, settings: settings)
        }

        if let panel = stagePanel {
            if isDraggingLaunchpad || activeDragID != nil || hoveredID != nil || isHoveringLaunchpad || panel.frame.contains(cursorLocationProvider()) {
                refreshHoverAndPassThrough()
            }
        }
    }

    private func refreshMassesAndSizes(now: Date, settings: BubbleSettings) {
        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        var topCoreRawBySystem: [String: CGFloat] = [:]
        for entry in store.pinnedEntries {
            guard let body = world.body(id: entry.id), body.isPrimary else { continue }
            let rawMass = CelestialMassResolver.resolvedMass(for: entry, now: now)
            topCoreRawBySystem[body.systemID] = max(topCoreRawBySystem[body.systemID] ?? 0, rawMass)
        }
        for entry in store.pinnedEntries {
            guard var body = world.body(id: entry.id) else { continue }
            let type = CelestialMassResolver.resolvedType(for: entry, now: now)
            let rawMass = CelestialMassResolver.resolvedMass(for: entry, now: now)
            let bodyScaleFactor: CGFloat = (settings.star.multiSystemEnabled && world.systems.count >= 4) ? 0.84 : 1.0
            let diameter = max(36.0, CelestialMassResolver.resolvedDiameter(for: entry, settings: settings, now: now) * bodyScaleFactor)
            let radius = diameter * 0.5
            let desiredMass: CGFloat
            if body.isPrimary {
                if settings.star.slingshotModeEnabled {
                    desiredMass = min(max(rawMass * 4.5, 260.0), 540.0)
                } else if body.coreCount >= 2 {
                    desiredMass = max(topCoreRawBySystem[body.systemID] ?? rawMass, 180.0)
                } else if !settings.star.multiSystemEnabled && world.bodies.count == 1 {
                    desiredMass = rawMass
                } else {
                    desiredMass = max(rawMass, 220.0)
                }
            } else {
                desiredMass = body.mass
            }
            if abs(body.radius - radius) > 0.25 || abs(body.rawMass - rawMass) > 0.05 || abs(body.mass - desiredMass) > 0.05 || body.celestialType != type {
                body.radius = radius
                body.rawMass = rawMass
                body.mass = desiredMass
                body.celestialType = type
                body.accentHex = type.accentHex
                world.upsert(body)
                if let item = itemViews[entry.id] {
                    let dim = StarMetrics.panelDimension(for: diameter)
                    let origin = itemOrigin(center: body.position, coreDiameter: diameter, stageOrigin: stageOrigin)
                    item.frame = NSRect(origin: origin, size: NSSize(width: dim, height: dim))
                    pushVisualState(for: entry, type: type, diameter: diameter, body: body, settings: settings)
                }
            }
        }
    }

    private func updateOverlay(
        stage: StarStageView,
        bounds: CGRect,
        stageOrigin: CGPoint,
        settings: BubbleSettings
    ) {
        let slingshotEnabled = settings.star.slingshotModeEnabled
        let multiEnabled = !slingshotEnabled && settings.star.multiSystemEnabled

        // 1. Static overlay (boundaries, gravity wells, arcade launchpad & waiting queue track)
        var staticState = StarStaticOverlayView.State()
        staticState.stageOrigin = stageOrigin
        staticState.showSystemBoundaries = multiEnabled && !world.systems.isEmpty
        staticState.systemRegions = multiEnabled ? world.systems : []
        if let activeSys = activeSystemDragID {
            staticState.highlightedSystemID = activeSys
        } else if let focusID = activeDragID ?? hoveredID, let body = world.body(id: focusID), multiEnabled {
            staticState.highlightedSystemID = body.systemID
        }

        var activeRecommended: RecommendedSlingshotTrajectory?
        if slingshotEnabled {
            let wells = world.bodies.filter(\.isPrimary)
            staticState.gravityWells = wells.map {
                StarStageOverlaySnapshotTypes.GravityWellSnapshot(
                    center: $0.position,
                    radius: $0.radius,
                    mass: $0.mass,
                    accentHex: $0.accentHex
                )
            }
            if !world.bodies.isEmpty {
                let layout = world.slingshotQueueSlotPositions(bounds: bounds)
                let handleRect = SlingshotLaunchpadGeometry.handleRect(
                    launchPoint: layout.launchPoint,
                    readyRadius: layout.readyRadius,
                    bounds: bounds
                )
                let hasReady = world.bodies.contains { $0.slingshotState == .ready }
                staticState.launchpad = StarStageOverlaySnapshotTypes.LaunchpadSnapshot(
                    launchPoint: layout.launchPoint,
                    readyRadius: layout.readyRadius,
                    queueDirX: layout.dirX,
                    queueSlotCenters: layout.orderedSlotCenters,
                    handleRect: handleRect,
                    isHandleHovered: isHoveringLaunchpad,
                    isHandleDragging: isDraggingLaunchpad,
                    hasReadyBody: hasReady
                )

                var wellsHasher = Hasher()
                for w in wells {
                    wellsHasher.combine(Int(w.position.x.rounded()))
                    wellsHasher.combine(Int(w.position.y.rounded()))
                    wellsHasher.combine(Int(w.mass.rounded()))
                    wellsHasher.combine(Int(w.radius.rounded()))
                }
                let recKey = RecommendedTrajectoryCacheKey(
                    lpX: Int(layout.launchPoint.x.rounded()),
                    lpY: Int(layout.launchPoint.y.rounded()),
                    readyR: Int(layout.readyRadius.rounded()),
                    gravityQ: Int((settings.star.clamped.gravityScale * 100.0).rounded()),
                    wellsHash: wellsHasher.finalize(),
                    boundsW: Int(bounds.width.rounded()),
                    boundsH: Int(bounds.height.rounded())
                )
                if cachedRecommendedKey != recKey {
                    cachedRecommendedKey = recKey
                    cachedRecommendedTrajectory = world.recommendedSlingshotTrajectory(
                        bounds: bounds,
                        gravityScale: CGFloat(settings.star.clamped.gravityScale)
                    )
                }
                activeRecommended = cachedRecommendedTrajectory
                staticState.recommendedTrajectory = activeRecommended
            }
        }
        stage.staticOverlayView.update(state: staticState)

        // 2. Trails overlay (revision-gated and throttled to <= 30 Hz)
        let nowMedia = CACurrentMediaTime()
        let showTrails = settings.star.showOrbitTrails
        if !showTrails || (nowMedia - lastTrailsRenderTime) >= (1.0 / 30.0) {
            lastTrailsRenderTime = nowMedia
            stage.trailsOverlayView.update(
                stageOrigin: stageOrigin,
                showTrails: showTrails,
                revision: world.trailRevision
            ) {
                world.bodies.map {
                    StarStageOverlaySnapshotTypes.TrailSnapshot(id: $0.id, accentHex: $0.accentHex, points: $0.trail)
                }
            }
        }

        // 3. Interactive overlay (focus ring, rubber-band tether, cached trajectory prediction, off-screen chevrons)
        var interactiveState = StarInteractiveOverlayView.State()
        interactiveState.stageOrigin = stageOrigin

        if slingshotEnabled {
            let insetBounds = bounds.insetBy(dx: 18.0, dy: 18.0)
            let cx = bounds.midX
            let cy = bounds.midY
            var indicators: [StarStageOverlaySnapshotTypes.OffScreenIndicatorSnapshot] = []
            var distances: [StarStageOverlaySnapshotTypes.FlightDistanceSnapshot] = []
            for body in world.bodies where !body.isPrimary && (body.slingshotState == .free || body.slingshotState == .returning) {
                let distText = body.flightDistancePt >= 1.0
                    ? StarPhysicsTuning.formatDistanceKm(body.flightDistancePt)
                    : ""
                if bounds.contains(body.position) {
                    if !distText.isEmpty {
                        let qx = (body.position.x * 2.0).rounded() * 0.5
                        let qy = (body.position.y * 2.0).rounded() * 0.5
                        distances.append(
                            StarStageOverlaySnapshotTypes.FlightDistanceSnapshot(
                                id: body.id,
                                center: CGPoint(x: qx, y: qy),
                                radius: body.radius,
                                distanceKmText: distText,
                                accentHex: body.accentHex,
                                isReturning: body.slingshotState == .returning
                            )
                        )
                    }
                } else if !body.isStagedInSlingshot {
                    let dx = body.position.x - cx
                    let dy = body.position.y - cy
                    let halfW = max(insetBounds.width * 0.5, 1.0)
                    let halfH = max(insetBounds.height * 0.5, 1.0)
                    let sx = abs(dx) > 1e-4 ? halfW / abs(dx) : .infinity
                    let sy = abs(dy) > 1e-4 ? halfH / abs(dy) : .infinity
                    let t = min(sx, sy)
                    let edgePt = CGPoint(
                        x: min(max(cx + dx * t, insetBounds.minX), insetBounds.maxX),
                        y: min(max(cy + dy * t, insetBounds.minY), insetBounds.maxY)
                    )
                    let outDx = body.position.x < bounds.minX ? bounds.minX - body.position.x : (body.position.x > bounds.maxX ? body.position.x - bounds.maxX : 0)
                    let outDy = body.position.y < bounds.minY ? bounds.minY - body.position.y : (body.position.y > bounds.maxY ? body.position.y - bounds.maxY : 0)
                    indicators.append(
                        StarStageOverlaySnapshotTypes.OffScreenIndicatorSnapshot(
                            id: body.id,
                            edgePoint: edgePt,
                            direction: CGVector(dx: dx, dy: dy),
                            accentHex: body.accentHex,
                            offScreenDistance: hypot(outDx, outDy),
                            distanceKmText: distText
                        )
                    )
                }
            }
            interactiveState.offScreenIndicators = indicators
            interactiveState.flightDistances = distances
        }

        if let focusID = activeDragID ?? hoveredID, let body = world.body(id: focusID) {
            interactiveState.focusRing = StarStageOverlaySnapshotTypes.FocusRingSnapshot(
                center: body.position,
                radius: body.radius,
                mass: body.mass,
                accentHex: body.accentHex
            )
            if slingshotEnabled && body.isDragging && !body.isPrimary {
                if (body.slingshotState == .ready || body.slingshotState == .advancing),
                   let rec = activeRecommended,
                   hypot(body.position.x - rec.suggestedPullPoint.x, body.position.y - rec.suggestedPullPoint.y) <= 26.0 {
                    interactiveState.recommendedPullMatchedPoint = rec.suggestedPullPoint
                }
                if let origin = world.dragOriginByID[focusID],
                   hypot(origin.x - body.position.x, origin.y - body.position.y) >= 14.0 {
                    interactiveState.slingshotAim = StarStageOverlaySnapshotTypes.SlingshotAimSnapshot(
                        origin: origin,
                        current: body.position,
                        accentHex: body.accentHex
                    )
                }
                let launchVel = world.slingshotLaunchVelocity(for: focusID)
                if hypot(launchVel.dx, launchVel.dy) > 25.0 {
                    var hasher = Hasher()
                    for w in world.bodies where w.isPrimary {
                        hasher.combine(Int(w.position.x.rounded()))
                        hasher.combine(Int(w.position.y.rounded()))
                        hasher.combine(Int(w.mass.rounded()))
                    }
                    let key = PredictedPathCacheKey(
                        id: focusID,
                        posX: Int(body.position.x.rounded()),
                        posY: Int(body.position.y.rounded()),
                        velX: Int(launchVel.dx.rounded()),
                        velY: Int(launchVel.dy.rounded()),
                        gravityQ: Int((settings.star.clamped.gravityScale * 100.0).rounded()),
                        wellsHash: hasher.finalize()
                    )
                    if cachedPredictedKey != key {
                        cachedPredictedKey = key
                        cachedPredictedPath = world.predictTrajectory(
                            for: focusID,
                            steps: 72,
                            dt: 1.0 / 30.0,
                            bounds: bounds,
                            gravityScale: CGFloat(settings.star.clamped.gravityScale),
                            tidalCircularization: 0.0,
                            slingshotMode: true
                        )
                    }
                    interactiveState.predictedPath = cachedPredictedPath
                    interactiveState.predictedAccentHex = body.accentHex
                } else {
                    cachedPredictedKey = nil
                    cachedPredictedPath = []
                }
            } else if activeSystemDragID == nil && !slingshotEnabled && body.isDragging && hypot(body.pointerVelocity.dx, body.pointerVelocity.dy) > 25.0 {
                interactiveState.predictedPath = world.predictTrajectory(
                    for: focusID,
                    steps: 44,
                    dt: 1.0 / 30.0,
                    bounds: bounds,
                    gravityScale: CGFloat(settings.star.clamped.gravityScale),
                    tidalCircularization: CGFloat(settings.star.clamped.tidalCircularization)
                )
                interactiveState.predictedAccentHex = body.accentHex
            }
        } else {
            cachedPredictedKey = nil
            cachedPredictedPath = []
        }

        // 4. Plain GPU-composited CALayer dot pool for lightweight explosion particles only
        stage.particleOverlayView.update(stageOrigin: stageOrigin, particles: world.debris)

        let isNonEmpty = interactiveState.focusRing != nil
            || !interactiveState.predictedPath.isEmpty
            || interactiveState.slingshotAim != nil
            || !interactiveState.offScreenIndicators.isEmpty
            || !interactiveState.flightDistances.isEmpty
            || interactiveState.recommendedPullMatchedPoint != nil
        let shouldPushInteractive = activeDragID != nil
            || isDraggingLaunchpad
            || hoveredID != nil
            || (!isNonEmpty && lastInteractiveWasNonEmpty)
            || (nowMedia - lastInteractiveRenderTime) >= (1.0 / 60.0)
        if shouldPushInteractive {
            lastInteractiveRenderTime = nowMedia
            lastInteractiveWasNonEmpty = isNonEmpty
            stage.interactiveOverlayView.update(state: interactiveState)
        }
    }

    // MARK: Mouse Pass-Through & Monitors

    private func installMouseMonitors() {
        guard globalMouseMonitor == nil, localMouseMonitor == nil else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            if event.type == .leftMouseUp {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.isDraggingLaunchpad || self.activeDragID != nil {
                        self.handleMouseUp(event: event)
                    }
                }
                return
            }
            guard let self, !self.pendingHoverRefresh else { return }
            self.pendingHoverRefresh = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingHoverRefresh = false
                self.refreshHoverAndPassThrough()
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
        pendingHoverRefresh = false
    }

    func hitTestLaunchpadHandle(atStagePoint stagePoint: NSPoint, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard settingsStore.settings.star.slingshotModeEnabled, !world.bodies.isEmpty else { return false }
        let bounds = desktopBounds
        let stageOrigin = stageFrame(for: bounds).origin
        let screenPt = CGPoint(x: stagePoint.x + stageOrigin.x, y: stagePoint.y + stageOrigin.y)
        let layout = world.slingshotQueueSlotPositions(bounds: bounds)
        let handleRect = SlingshotLaunchpadGeometry.handleRect(
            launchPoint: layout.launchPoint,
            readyRadius: layout.readyRadius,
            bounds: bounds
        )
        if handleRect.insetBy(dx: -5.0, dy: -5.0).contains(screenPt) {
            return true
        }
        let hasReadyBody = world.bodies.contains { $0.slingshotState == .ready }
        if !hasReadyBody || modifiers.contains(.option) {
            let ringR = SlingshotLaunchpadGeometry.ringRadius(for: layout.readyRadius)
            if hypot(screenPt.x - layout.launchPoint.x, screenPt.y - layout.launchPoint.y) <= (ringR + 6.0) {
                return true
            }
        }
        return false
    }

    func refreshHoverAndPassThrough() {
        guard let panel = stagePanel, let stage = stageView else { return }
        if isDraggingLaunchpad || activeDragID != nil {
            if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
            if activeDragID != nil { updateHoveredID(activeDragID) }
            return
        }
        let cursor = cursorLocationProvider()
        let stagePt = stage.convert(
            NSPoint(x: cursor.x - panel.frame.origin.x, y: cursor.y - panel.frame.origin.y),
            from: nil
        )
        let hitLaunchpad = hitTestLaunchpadHandle(atStagePoint: stagePt, modifiers: NSEvent.modifierFlags)
        let hit = hitLaunchpad ? nil : stage.topStarItem(at: stagePt)
        let shouldIgnore = (!hitLaunchpad && hit == nil)
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
        if isHoveringLaunchpad != hitLaunchpad {
            isHoveringLaunchpad = hitLaunchpad
            if hitLaunchpad {
                NSCursor.openHand.set()
            } else if hit == nil {
                NSCursor.arrow.set()
            }
        }
        updateHoveredID(hit?.entryID)
    }

    private func updateHoveredID(_ newID: String?) {
        guard hoveredID != newID else { return }
        let oldID = hoveredID
        hoveredID = newID
        if activeDragID == nil && !isDraggingLaunchpad {
            if newID != nil || isHoveringLaunchpad { NSCursor.openHand.set() }
            else if oldID != nil { NSCursor.arrow.set() }
        }
        let settings = settingsStore.settings
        for id in [oldID, newID].compactMap({ $0 }) {
            guard let body = world.body(id: id),
                  let entry = store.entries.first(where: { $0.id == id }) else { continue }
            pushVisualState(for: entry, type: body.celestialType, diameter: body.radius * 2, body: body, settings: settings)
        }
    }

    // MARK: Mouse Interactions

    func handleLaunchpadMouseDown(event: NSEvent) {
        dismissDetailCard()
        isDraggingLaunchpad = true
        activeDragID = nil
        activeSystemDragID = nil
        if let panel = stagePanel, panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
        NSCursor.closedHand.set()
        let cursor = cursorLocationProvider()
        let lp = world.resolvedSlingshotLaunchPoint(in: desktopBounds)
        launchpadDragOffset = CGSize(width: lp.x - cursor.x, height: lp.y - cursor.y)
        ensureSimulationRunning()
    }

    func handleMouseDown(entryID: String, event: NSEvent) {
        guard let body = world.body(id: entryID) else { return }
        isDraggingLaunchpad = false
        activeDragID = entryID
        lastDraggedCursor = nil
        if let panel = stagePanel, panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
        NSCursor.closedHand.set()

        let cursor = cursorLocationProvider()
        dragGrabOffset = CGSize(width: body.position.x - cursor.x, height: body.position.y - cursor.y)
        dragAccumulatedTravel = 0
        dragStartTime = CACurrentMediaTime()
        dragStartCursor = cursor

        if !settingsStore.settings.star.slingshotModeEnabled && settingsStore.settings.star.multiSystemEnabled {
            activeSystemDragID = body.systemID
            lastSystemDragCursor = cursor
        } else {
            activeSystemDragID = nil
            world.beginDrag(id: entryID, at: body.position, time: dragStartTime)
        }

        if let updated = world.body(id: entryID), let entry = store.entries.first(where: { $0.id == entryID }) {
            pushVisualState(for: entry, type: updated.celestialType, diameter: updated.radius * 2, body: updated, settings: settingsStore.settings)
        }
        ensureSimulationRunning()
    }

    func handleMouseDragged(event: NSEvent) {
        if isDraggingLaunchpad {
            let cursor = cursorLocationProvider()
            let target = CGPoint(x: cursor.x + launchpadDragOffset.width, y: cursor.y + launchpadDragOffset.height)
            world.setSlingshotLaunchPoint(target, bounds: desktopBounds, snapReadyBody: true)
            ensureSimulationRunning()
            return
        }
        guard let id = activeDragID else { return }
        let cursor = cursorLocationProvider()
        let cursorTravel = hypot(cursor.x - dragStartCursor.x, cursor.y - dragStartCursor.y)
        if inspectedEntryID != nil {
            if dragAccumulatedTravel < 5.0 && cursorTravel < 5.0 && id == inspectedEntryID {
                return
            }
            dismissDetailCard()
        }

        if let sysDragID = activeSystemDragID {
            let delta = CGVector(dx: cursor.x - lastSystemDragCursor.x, dy: cursor.y - lastSystemDragCursor.y)
            let applied = world.translateSystem(id: sysDragID, delta: delta, bounds: desktopBounds)
            dragAccumulatedTravel += hypot(applied.dx, applied.dy)
            lastSystemDragCursor = cursor
            ensureSimulationRunning()
            return
        }

        guard let body = world.body(id: id), body.isDragging else { return }
        let rawCenter = CGPoint(x: cursor.x + dragGrabOffset.width, y: cursor.y + dragGrabOffset.height)
        let clamped = clampCenter(rawCenter, radius: body.radius, bounds: desktopBounds)
        dragAccumulatedTravel += hypot(clamped.x - body.position.x, clamped.y - body.position.y)
        world.drag(id: id, to: clamped, time: CACurrentMediaTime())
        lastDraggedCursor = cursor
        ensureSimulationRunning()
    }

    func handleMouseUp(event: NSEvent) {
        if isDraggingLaunchpad {
            isDraggingLaunchpad = false
            savedSlingshotLaunchPoint = world.slingshotLaunchPoint
            Self.persistSavedSlingshotLaunchPoint(savedSlingshotLaunchPoint)
            NSCursor.openHand.set()
            refreshHoverAndPassThrough()
            ensureSimulationRunning()
            return
        }
        guard let id = activeDragID else {
            activeSystemDragID = nil
            refreshHoverAndPassThrough()
            return
        }
        let now = CACurrentMediaTime()
        let cursor = cursorLocationProvider()
        let cursorTravel = hypot(cursor.x - dragStartCursor.x, cursor.y - dragStartCursor.y)
        let holdDuration = now - dragStartTime

        if let sysDragID = activeSystemDragID {
            activeSystemDragID = nil
            if dragAccumulatedTravel >= 5.0, let region = world.system(id: sysDragID) {
                savedSystemCenters[sysDragID] = region.center
                Self.persistSavedSystemCenters(savedSystemCenters)
            }
        } else if let body = world.body(id: id), body.isDragging {
            world.endDrag(id: id, time: now, slingshotMode: settingsStore.settings.star.slingshotModeEnabled)
        }
        activeDragID = nil
        lastDraggedCursor = nil

        if event.clickCount >= 2 && dragAccumulatedTravel < 6.0 && cursorTravel < 6.0 {
            dismissDetailCard()
            openEntryInMemo(id)
        } else if event.clickCount == 1 && dragAccumulatedTravel < 5.0 && cursorTravel < 5.0 && holdDuration < 0.35 {
            if inspectedEntryID == id {
                dismissDetailCard()
            } else {
                presentDetailCard(for: id)
            }
        }

        if let post = world.body(id: id), let entry = store.entries.first(where: { $0.id == id }) {
            pushVisualState(for: entry, type: post.celestialType, diameter: post.radius * 2, body: post, settings: settingsStore.settings)
        }
        refreshHoverAndPassThrough()
        ensureSimulationRunning()
    }

    // MARK: Detail Card Inspection

    func presentDetailCard(for entryID: String) {
        guard let entry = store.pinnedEntries.first(where: { $0.id == entryID }),
              let body = world.body(id: entryID) else {
            dismissDetailCard()
            return
        }
        if let prev = inspectedEntryID, prev != entryID {
            world.setLocked(id: prev, locked: false)
        }
        inspectedEntryID = entryID
        world.setLocked(id: entryID, locked: true)

        let sysPrefix: String
        if settingsStore.settings.star.multiSystemEnabled,
           let sysTitle = world.system(id: body.systemID)?.title,
           !sysTitle.isEmpty {
            sysPrefix = "\(sysTitle) · "
        } else {
            sysPrefix = ""
        }
        let summary = "\(sysPrefix)\(body.celestialType.displayName) · \(body.celestialType.realWorldMassLabel)"
        if let vm = detailCardViewModel {
            vm.entry = entry
            vm.colorHex = body.accentHex
            vm.celestialSummary = summary
            configureDetailCardCallbacks(vm, entryID: entryID)
        } else {
            let vm = BubbleDetailCardViewModel(entry: entry, colorHex: body.accentHex, celestialSummary: summary)
            configureDetailCardCallbacks(vm, entryID: entryID)
            detailCardViewModel = vm
            detailCardHostingView = NSHostingView(rootView: BubbleDetailCardView(viewModel: vm))
        }

        let panel = ensureDetailCardPanel()
        panel.level = NSWindow.Level(rawValue: desiredWindowLevel(for: settingsStore.settings).rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if let hosting = detailCardHostingView, panel.contentView !== hosting {
            panel.contentView = hosting
        }
        repositionDetailCard(for: entryID, body: body)
        panel.orderFrontRegardless()
        installCardDismissMonitors()
        pushVisualState(for: entry, type: body.celestialType, diameter: body.radius * 2, body: body, settings: settingsStore.settings)
    }

    func dismissDetailCard() {
        removeCardDismissMonitors()
        let oldID = inspectedEntryID
        inspectedEntryID = nil
        if let oldID {
            world.setLocked(id: oldID, locked: false)
            if let body = world.body(id: oldID), let entry = store.entries.first(where: { $0.id == oldID }) {
                pushVisualState(for: entry, type: body.celestialType, diameter: body.radius * 2, body: body, settings: settingsStore.settings)
            }
        }
        detailCardPanel?.orderOut(nil)
    }

    private func configureDetailCardCallbacks(_ vm: BubbleDetailCardViewModel, entryID: String) {
        vm.onClose = { [weak self] in self?.dismissDetailCard() }
        vm.onToggleComplete = { [weak self] in
            self?.dismissDetailCard()
            self?.store.toggle(entryID)
        }
        vm.onEdit = { [weak self] in
            self?.dismissDetailCard()
            self?.openEntryInMemo(entryID)
        }
        vm.onUnpin = { [weak self] in
            self?.dismissDetailCard()
            self?.store.togglePin(entryID)
        }
    }

    private func ensureDetailCardPanel() -> BubbleDetailCardPanel {
        if let existing = detailCardPanel {
            existing.onEscape = { [weak self] in self?.dismissDetailCard() }
            return existing
        }
        let panel = BubbleDetailCardPanel(
            contentRect: NSRect(x: 0, y: 0, width: BubbleDetailCardView.cardWidth, height: 190),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.onEscape = { [weak self] in self?.dismissDetailCard() }
        detailCardPanel = panel
        return panel
    }

    private func repositionDetailCard(for entryID: String, body: StarBody) {
        guard let panel = detailCardPanel, let hosting = detailCardHostingView else { return }
        hosting.layoutSubtreeIfNeeded()
        let fitted = hosting.fittingSize
        let cardSize = CGSize(width: BubbleDetailCardView.cardWidth, height: min(max(fitted.height, 118.0), 340.0))
        let frame = BubbleCardPlacement.cardFrame(
            bubbleCenter: body.position,
            bubbleRadius: body.radius,
            cardSize: cardSize,
            bounds: desktopBounds
        )
        panel.setFrame(frame, display: true)
    }

    private func syncDetailCardIfNeeded() {
        guard let id = inspectedEntryID else { return }
        guard settingsStore.settings.bubblesEnabled,
              settingsStore.settings.displayMode == .stars,
              let entry = store.pinnedEntries.first(where: { $0.id == id }),
              let body = world.body(id: id) else {
            dismissDetailCard()
            return
        }
        if let vm = detailCardViewModel {
            let sysPrefix: String
            if settingsStore.settings.star.multiSystemEnabled,
               let sysTitle = world.system(id: body.systemID)?.title,
               !sysTitle.isEmpty {
                sysPrefix = "\(sysTitle) · "
            } else {
                sysPrefix = ""
            }
            vm.entry = entry
            vm.colorHex = body.accentHex
            vm.celestialSummary = "\(sysPrefix)\(body.celestialType.displayName) · \(body.celestialType.realWorldMassLabel)"
            configureDetailCardCallbacks(vm, entryID: id)
        }
        repositionDetailCard(for: id, body: body)
    }

    private func installCardDismissMonitors() {
        guard cardDismissGlobalMonitor == nil, cardDismissLocalMonitor == nil else { return }
        cardDismissGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.inspectedEntryID != nil else { return }
                let pt = NSEvent.mouseLocation
                if self.detailCardPanel?.frame.contains(pt) == true || self.isScreenPointOnStar(pt) { return }
                self.dismissDetailCard()
            }
        }
        cardDismissLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, self.inspectedEntryID != nil else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 {
                    self.dismissDetailCard()
                    return nil
                }
                return event
            }
            let pt = NSEvent.mouseLocation
            if self.detailCardPanel?.frame.contains(pt) == true || self.isScreenPointOnStar(pt) { return event }
            self.dismissDetailCard()
            return event
        }
    }

    private func removeCardDismissMonitors() {
        if let cardDismissGlobalMonitor {
            NSEvent.removeMonitor(cardDismissGlobalMonitor)
            self.cardDismissGlobalMonitor = nil
        }
        if let cardDismissLocalMonitor {
            NSEvent.removeMonitor(cardDismissLocalMonitor)
            self.cardDismissLocalMonitor = nil
        }
    }

    private func isScreenPointOnStar(_ screenPoint: CGPoint) -> Bool {
        guard let panel = stagePanel, let stage = stageView else { return false }
        let pt = stage.convert(
            NSPoint(x: screenPoint.x - panel.frame.origin.x, y: screenPoint.y - panel.frame.origin.y),
            from: nil
        )
        return stage.topStarItem(at: pt) != nil || hitTestLaunchpadHandle(atStagePoint: pt, modifiers: NSEvent.modifierFlags)
    }

    // MARK: Context Menu

    func presentContextMenu(entryID: String, event: NSEvent) {
        dismissDetailCard()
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

        let editItem = NSMenuItem(
            title: "Edit in Memo…",
            action: #selector(menuEditEntry(_:)),
            keyEquivalent: ""
        )
        editItem.target = self
        editItem.representedObject = entryID
        editItem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        menu.addItem(editItem)

        menu.addItem(.separator())

        // Celestial Body picker submenu
        let bodyMenu = NSMenu()
        let autoItem = NSMenuItem(
            title: "Auto (by Importance & Due Date)",
            action: #selector(menuPickCelestialType(_:)),
            keyEquivalent: ""
        )
        autoItem.target = self
        autoItem.representedObject = [entryID, ""]
        autoItem.state = (entry.resolvedCelestialOverride == nil) ? .on : .off
        bodyMenu.addItem(autoItem)
        bodyMenu.addItem(.separator())

        for celestial in CelestialBodyType.allCases {
            let item = NSMenuItem(
                title: "\(celestial.title) (\(celestial.chineseName) · \(celestial.realWorldMassLabel))",
                action: #selector(menuPickCelestialType(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = [entryID, celestial.rawValue]
            item.state = (entry.resolvedCelestialOverride == celestial) ? .on : .off
            bodyMenu.addItem(item)
        }

        let bodyRoot = NSMenuItem(title: "Celestial Body", action: nil, keyEquivalent: "")
        bodyRoot.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        bodyRoot.submenu = bodyMenu
        menu.addItem(bodyRoot)

        menu.addItem(.separator())

        if settingsStore.settings.star.slingshotModeEnabled {
            let reloadItem = NSMenuItem(
                title: "Reload Launch Queue",
                action: #selector(menuReloadSlingshotQueue(_:)),
                keyEquivalent: ""
            )
            reloadItem.target = self
            reloadItem.image = NSImage(systemSymbolName: "arrow.uturn.backward.circle", accessibilityDescription: nil)
            menu.addItem(reloadItem)
        }

        let reorbitItem = NSMenuItem(
            title: settingsStore.settings.star.slingshotModeEnabled ? "Reset Slingshot Arena" : "Re-establish Stable Orbits",
            action: #selector(menuReorbit(_:)),
            keyEquivalent: ""
        )
        reorbitItem.target = self
        reorbitItem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        menu.addItem(reorbitItem)

        let multiItem = NSMenuItem(
            title: "Multi-System Mode",
            action: #selector(menuToggleMultiSystem(_:)),
            keyEquivalent: ""
        )
        multiItem.target = self
        multiItem.state = settingsStore.settings.star.multiSystemEnabled ? .on : .off
        menu.addItem(multiItem)

        let slingshotItem = NSMenuItem(
            title: "Gravity Slingshot Mode",
            action: #selector(menuToggleSlingshotMode(_:)),
            keyEquivalent: ""
        )
        slingshotItem.target = self
        slingshotItem.state = settingsStore.settings.star.slingshotModeEnabled ? .on : .off
        menu.addItem(slingshotItem)

        let groupSubmenu = NSMenu()
        for grouping in StarSystemGrouping.allCases {
            let item = NSMenuItem(
                title: grouping.displayName,
                action: #selector(menuSelectGrouping(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = grouping.rawValue
            item.state = (settingsStore.settings.star.systemGrouping == grouping) ? .on : .off
            groupSubmenu.addItem(item)
        }
        let groupRoot = NSMenuItem(title: "Group Systems By", action: nil, keyEquivalent: "")
        groupRoot.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        groupRoot.submenu = groupSubmenu
        menu.addItem(groupRoot)

        let trailsItem = NSMenuItem(
            title: "Show Orbit Trails",
            action: #selector(menuToggleTrails(_:)),
            keyEquivalent: ""
        )
        trailsItem.target = self
        trailsItem.state = settingsStore.settings.star.showOrbitTrails ? .on : .off
        menu.addItem(trailsItem)

        let explosionsItem = NSMenuItem(
            title: "Collision Explosion Particles",
            action: #selector(menuToggleCollisionExplosions(_:)),
            keyEquivalent: ""
        )
        explosionsItem.target = self
        explosionsItem.state = settingsStore.settings.star.collisionExplosionsEnabled ? .on : .off
        menu.addItem(explosionsItem)

        let floatItem = NSMenuItem(
            title: "Float Above Windows",
            action: #selector(menuToggleFloat(_:)),
            keyEquivalent: ""
        )
        floatItem.target = self
        floatItem.state = settingsStore.settings.floatAboveWindows ? .on : .off
        menu.addItem(floatItem)

        menu.addItem(.separator())

        let switchBubbles = NSMenuItem(
            title: "Switch to Desktop Bubbles",
            action: #selector(menuSwitchToBubbles(_:)),
            keyEquivalent: ""
        )
        switchBubbles.target = self
        switchBubbles.image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: nil)
        menu.addItem(switchBubbles)

        let switchStickies = NSMenuItem(
            title: "Switch to Desktop Stickies",
            action: #selector(menuSwitchToStickies(_:)),
            keyEquivalent: ""
        )
        switchStickies.target = self
        switchStickies.image = NSImage(systemSymbolName: "square.text.square", accessibilityDescription: nil)
        menu.addItem(switchStickies)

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
            title: "Star Mode Settings…",
            action: #selector(menuOpenSettings(_:)),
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

    @objc private func menuPickCelestialType(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        let selected = pair[1].isEmpty ? nil : CelestialBodyType(rawValue: pair[1])
        store.setCelestialType(pair[0], type: selected)
    }

    @objc private func menuReloadSlingshotQueue(_ sender: NSMenuItem) {
        dismissDetailCard()
        guard settingsStore.settings.star.slingshotModeEnabled else { return }
        world.reloadSlingshotQueue(bounds: desktopBounds)
        previousPositionsByID.removeAll(keepingCapacity: true)
        cachedPredictedKey = nil
        cachedPredictedPath = []
        cachedRecommendedKey = nil
        cachedRecommendedTrajectory = nil
        ensureSimulationRunning()
    }

    @objc private func menuReorbit(_ sender: NSMenuItem) {
        rearrangeStableOrbits()
    }

    @objc private func menuToggleMultiSystem(_ sender: NSMenuItem) {
        settingsStore.update {
            $0.star.multiSystemEnabled.toggle()
            if $0.star.multiSystemEnabled {
                $0.star.slingshotModeEnabled = false
            }
        }
    }

    @objc private func menuToggleSlingshotMode(_ sender: NSMenuItem) {
        settingsStore.update {
            $0.star.slingshotModeEnabled.toggle()
            if $0.star.slingshotModeEnabled {
                $0.star.multiSystemEnabled = false
            }
        }
    }

    @objc private func menuSelectGrouping(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let grouping = StarSystemGrouping(rawValue: raw) else { return }
        settingsStore.update {
            $0.star.systemGrouping = grouping
            $0.star.multiSystemEnabled = true
        }
    }

    private static func loadSavedSystemCenters() -> [String: CGPoint] {
        guard let dict = UserDefaults.standard.dictionary(forKey: savedSystemCentersKey) else { return [:] }
        var output: [String: CGPoint] = [:]
        for (id, raw) in dict {
            if let coords = raw as? [Double], coords.count == 2,
               coords[0].isFinite, coords[1].isFinite {
                output[id] = CGPoint(x: coords[0], y: coords[1])
            }
        }
        return output
    }

    private static func persistSavedSystemCenters(_ centers: [String: CGPoint]) {
        let serialized = centers.mapValues { [Double($0.x), Double($0.y)] }
        UserDefaults.standard.set(serialized, forKey: savedSystemCentersKey)
    }

    private static func loadSavedSlingshotLaunchPoint() -> CGPoint? {
        guard let coords = UserDefaults.standard.array(forKey: savedSlingshotLaunchPointKey) as? [Double],
              coords.count == 2,
              coords[0].isFinite, coords[1].isFinite else { return nil }
        return CGPoint(x: coords[0], y: coords[1])
    }

    private static func persistSavedSlingshotLaunchPoint(_ point: CGPoint?) {
        if let point {
            UserDefaults.standard.set([Double(point.x), Double(point.y)], forKey: savedSlingshotLaunchPointKey)
        } else {
            UserDefaults.standard.removeObject(forKey: savedSlingshotLaunchPointKey)
        }
    }

    @objc private func menuToggleTrails(_ sender: NSMenuItem) {
        settingsStore.update { $0.star.showOrbitTrails.toggle() }
    }

    @objc private func menuToggleCollisionExplosions(_ sender: NSMenuItem) {
        settingsStore.update { $0.star.collisionExplosionsEnabled.toggle() }
    }

    @objc private func menuToggleFloat(_ sender: NSMenuItem) {
        settingsStore.update { $0.floatAboveWindows.toggle() }
    }

    @objc private func menuSwitchToBubbles(_ sender: NSMenuItem) {
        settingsStore.update { $0.displayMode = .bubbles }
    }

    @objc private func menuSwitchToStickies(_ sender: NSMenuItem) {
        settingsStore.update { $0.displayMode = .stickies }
    }

    @objc private func menuUnpinEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.togglePin(id)
    }

    @objc private func menuOpenSettings(_ sender: NSMenuItem) {
        openSettings()
    }

    // MARK: Notifications & Main Window Helpers

    @objc private func handleScreenParametersChanged() {
        reconcileStars()
    }

    @objc private func handleReorbitRequested() {
        guard settingsStore.settings.bubblesEnabled, settingsStore.settings.displayMode == .stars else { return }
        rearrangeStableOrbits()
    }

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
            !(win is BubbleStagePanel) && !(win is BubbleDetailCardPanel) && !(win is StickyNotePanel) && !(win is StarStagePanel) && win.canBecomeMain && (win.isVisible || win.isMiniaturized)
        }
    }

    private func activateMainMemoWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where !(window is BubbleStagePanel) && !(window is BubbleDetailCardPanel) && !(window is StickyNotePanel) && !(window is StarStagePanel) && window.canBecomeMain {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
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
}
