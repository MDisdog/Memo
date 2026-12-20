import AppKit
import QuartzCore
import SwiftUI

// MARK: - Star Mode Metrics

enum StarMetrics {
    /// Celestial sprite extent relative to core diameter (matches `CelestialRenderer.coordExtent`).
    static let spriteScale: CGFloat = 1.75
    /// View canvas extent relative to core diameter, leaving room below the body for the title pill.
    static let canvasScale: CGFloat = 2.05

    static func panelDimension(for coreDiameter: CGFloat) -> CGFloat {
        max(coreDiameter * canvasScale, coreDiameter + 84.0)
    }

    static func spriteDimension(for coreDiameter: CGFloat) -> CGFloat {
        coreDiameter * spriteScale
    }

    static func deterministicSeed(for id: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash
    }
}

// MARK: - Content State & Persistent ViewModel

struct StarContentState: Equatable {
    var entry: Entry
    var celestialType: CelestialBodyType
    var diameter: CGFloat
    var showClassLabel: Bool
    var isHovered: Bool
    var isDragging: Bool
    var isSelected: Bool
}

@MainActor
final class StarViewModel: ObservableObject {
    @Published var content: StarContentState

    init(content: StarContentState) {
        self.content = content
    }
}

// MARK: - Cosmic Backdrop (Previews in Settings & EntryEditor)

struct CosmicPreviewBackdrop: View {
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [
                    Color(red: 0.11, green: 0.14, blue: 0.28),
                    Color(red: 0.04, green: 0.06, blue: 0.13),
                    Color(red: 0.02, green: 0.03, blue: 0.07)
                ],
                center: .center,
                startRadius: 8,
                endRadius: 110
            )
            Canvas { context, size in
                var state: UInt64 = 0x517C_C1B7_2722_0A95
                func next() -> CGFloat {
                    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    return CGFloat((state >> 32) & 0xFFFF) / CGFloat(UInt16.max)
                }
                for _ in 0..<28 {
                    let x = next() * size.width
                    let y = next() * size.height
                    let r = 0.45 + next() * 1.15
                    let a = 0.25 + next() * 0.65
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                        with: .color(.white.opacity(Double(a)))
                    )
                }
            }
        }
    }
}

// MARK: - SwiftUI Celestial Body Face (Shared Across Stage, Settings, EntryEditor)

struct StarFaceView: View {
    let entry: Entry
    let type: CelestialBodyType
    let diameter: CGFloat
    var showClassLabel: Bool = false
    var showTitle: Bool = true
    var isHovered: Bool = false
    var isDragging: Bool = false
    var isSelected: Bool = false
    var seed: UInt32 = 42

    @Environment(\.displayScale) private var displayScale

    private var spriteDimension: CGFloat {
        StarMetrics.spriteDimension(for: diameter)
    }

    private var panelDimension: CGFloat {
        StarMetrics.panelDimension(for: diameter)
    }

    private var spec: CelestialRenderSpec {
        CelestialRenderSpec(
            coreDiameter: diameter,
            displayScale: displayScale,
            type: type,
            seed: seed,
            isHighlighted: false
        )
    }

    var body: some View {
        ZStack {
            if let cgImage = CelestialRenderer.image(for: spec) {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .brightness(isHovered || isDragging || isSelected ? 0.08 : 0.0)
                    .frame(width: spriteDimension, height: spriteDimension)
            }

            if isSelected {
                Circle()
                    .strokeBorder(BubbleColor.color(type.accentHex).opacity(0.65), lineWidth: 2.0)
                    .frame(width: diameter * 1.14, height: diameter * 1.14)
                    .shadow(color: BubbleColor.color(type.accentHex).opacity(0.50), radius: 5)
            }

            if showTitle {
                VStack(spacing: 2) {
                    Text(entry.title.isEmpty ? "Untitled" : entry.title)
                        .font(.system(size: max(9.5, min(11.5, diameter * 0.165)), weight: .medium))
                        .foregroundStyle(.white.opacity(0.96))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.0)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.44))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(BubbleColor.color(type.accentHex).opacity(0.28), lineWidth: 0.6)
                                )
                        )
                        .shadow(color: .black.opacity(0.55), radius: 2.5, y: 1)

                    if showClassLabel {
                        Text("\(type.chineseName) · \(type.realWorldMassLabel)")
                            .font(.system(size: max(8.0, min(9.5, diameter * 0.115)), weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.2)
                            .background(Color.black.opacity(0.42), in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(BubbleColor.color(type.accentHex).opacity(0.32), lineWidth: 0.5)
                            )
                    }
                }
                .frame(maxWidth: max(96.0, diameter * 1.85))
                .offset(y: diameter * 0.58 + (showClassLabel ? 14.0 : 8.0))
            }
        }
        .frame(width: panelDimension, height: panelDimension)
        .allowsHitTesting(false)
    }
}

// MARK: - Persistent Content View Inside NSHostingView

struct StarItemContentView: View {
    @ObservedObject var viewModel: StarViewModel

    var body: some View {
        let c = viewModel.content
        StarFaceView(
            entry: c.entry,
            type: c.celestialType,
            diameter: c.diameter,
            showClassLabel: c.showClassLabel,
            showTitle: true,
            isHovered: c.isHovered,
            isDragging: c.isDragging,
            isSelected: c.isSelected,
            seed: StarMetrics.deterministicSeed(for: c.entry.id)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(c.entry.title), \(c.celestialType.title), \(c.celestialType.realWorldMassLabel)")
        .accessibilityHint("Click to lock and inspect. Drag and flick to launch into a new orbit. Double-click to edit in Memo. Right-click to choose celestial appearance.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Desktop Stage Item View (GPU Scale Transform + Generous Hit Circle)

final class StarItemView: NSView {
    let entryID: String
    private(set) var coreDiameter: CGFloat
    private let viewModel: StarViewModel
    private let hostingView: NSHostingView<StarItemContentView>
    private var currentScale: CGFloat = 1.0
    private var currentAlpha: CGFloat = 1.0
    private var currentTidalStretch: CGFloat = 0.0
    private var currentTidalAngle: CGFloat = 0.0
    var isInteractive: Bool = true

    init(content: StarContentState, entryID: String) {
        self.entryID = entryID
        self.coreDiameter = content.diameter
        let vm = StarViewModel(content: content)
        self.viewModel = vm
        self.hostingView = NSHostingView(rootView: StarItemContentView(viewModel: vm))
        let dim = StarMetrics.panelDimension(for: content.diameter)
        super.init(frame: NSRect(x: 0, y: 0, width: dim, height: dim))

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        addSubview(hostingView)
        updateRasterizationScale()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateRasterizationScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateRasterizationScale()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateRasterizationScale() {
        hostingView.layer?.shouldRasterize = false
    }

    func isPointInsideBody(_ localPoint: NSPoint) -> Bool {
        guard isInteractive && !isHidden else { return false }
        let cx = bounds.midX
        let cy = bounds.midY
        let hitR = max(coreDiameter * 0.54 * currentScale, 24.0)
        let dx = localPoint.x - cx
        let dy = localPoint.y - cy
        if (dx * dx + dy * dy) <= (hitR * hitR) {
            return true
        }
        // Also allow grabbing the task by its compact label pill just below the core (AppKit +y up)
        let labelCenterY = cy - (coreDiameter * 0.58 + 10.0) * currentScale
        let halfW = max(44.0, coreDiameter * 0.85 * currentScale)
        let labelRect = NSRect(x: cx - halfW, y: labelCenterY - 14.0, width: halfW * 2.0, height: 28.0)
        return labelRect.contains(localPoint)
    }

    func applyContent(_ content: StarContentState) {
        coreDiameter = content.diameter
        viewModel.content = content
    }

    func stepVisualScale(isDragging: Bool, isHovered: Bool, dt: CGFloat) {
        stepVisualTransform(baseScale: 1.0, targetAlpha: 1.0, isDragging: isDragging, isHovered: isHovered, dt: dt)
    }

    func stepVisualTransform(
        baseScale: CGFloat,
        targetAlpha: CGFloat,
        isDragging: Bool,
        isHovered: Bool,
        dt: CGFloat,
        tidalStretch: CGFloat = 0.0,
        tidalAngle: CGFloat = 0.0
    ) {
        let interactiveBoost: CGFloat = isDragging ? 1.09 : (isHovered ? 1.05 : 1.0)
        let targetScale = baseScale * interactiveBoost
        let blend = 1.0 - exp(-18.0 * dt)
        let nextScale = currentScale + (targetScale - currentScale) * blend
        let nextAlpha = currentAlpha + (targetAlpha - currentAlpha) * blend

        let scaleChanged = abs(nextScale - currentScale) > 0.001
        let alphaChanged = abs(nextAlpha - currentAlpha) > 0.004
        guard scaleChanged || alphaChanged else { return }

        guard let targetLayer = hostingView.layer else { return }
        if scaleChanged {
            currentScale = nextScale
            let cx = hostingView.bounds.midX
            let cy = hostingView.bounds.midY
            var t = CATransform3DIdentity
            t = CATransform3DTranslate(t, cx, cy, 0)
            t = CATransform3DScale(t, nextScale, nextScale, 1.0)
            t = CATransform3DTranslate(t, -cx, -cy, 0)
            targetLayer.transform = t
        }
        if alphaChanged {
            currentAlpha = nextAlpha
            targetLayer.opacity = Float(nextAlpha)
        }
    }
}

// MARK: - Cached CGColor & Launchpad Handle Geometry

@MainActor
enum StarOverlayColorCache {
    static let deviceRGB = CGColorSpaceCreateDeviceRGB()
    private static var cache: [String: CGColor] = [:]
    private static var rgbCache: [String: (CGFloat, CGFloat, CGFloat)] = [:]
    private static var blackbodyCache: [String: CGColor] = [:]

    static func cgColor(for hex: String) -> CGColor {
        if let hit = cache[hex] { return hit }
        let color = BubbleColor.nsColor(hex).cgColor
        cache[hex] = color
        return color
    }

    static func rgb(for hex: String) -> (CGFloat, CGFloat, CGFloat) {
        if let hit = rgbCache[hex] { return hit }
        let ns = BubbleColor.nsColor(hex).usingColorSpace(.deviceRGB) ?? NSColor.white
        let tuple = (ns.redComponent, ns.greenComponent, ns.blueComponent)
        rgbCache[hex] = tuple
        return tuple
    }

    /// Smooth astrophysical blackbody cooling curve with quantized caching so debris/bridges allocate zero `CGColor`s per frame in steady state.
    static func blackbodyColor(heat: CGFloat, accentHex: String, alpha: CGFloat) -> CGColor {
        let hQ = min(max(Int((heat * 15.0).rounded()), 0), 15)
        let aQ = min(max(Int((alpha * 24.0).rounded()), 0), 24)
        let key = "\(accentHex)|\(hQ)|\(aQ)"
        if let hit = blackbodyCache[key] { return hit }
        if blackbodyCache.count > 2048 {
            blackbodyCache.removeAll(keepingCapacity: true)
        }
        let h = CGFloat(hQ) / 15.0
        let aVal = CGFloat(aQ) / 24.0
        let a = rgb(for: accentHex)
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        if h >= 0.68 {
            let t = (h - 0.68) / 0.32
            r = 1.0
            g = 0.84 + (0.98 - 0.84) * t
            b = 0.44 + (0.95 - 0.44) * t
        } else if h >= 0.35 {
            let t = (h - 0.35) / 0.33
            r = 0.98 + (1.0 - 0.98) * t
            g = 0.42 + (0.84 - 0.42) * t
            b = 0.16 + (0.44 - 0.16) * t
        } else {
            let t = h / 0.35
            r = a.0 + (0.98 - a.0) * t
            g = a.1 + (0.42 - a.1) * t
            b = a.2 + (0.16 - a.2) * t
        }
        let color = CGColor(colorSpace: deviceRGB, components: [r, g, b, aVal])
            ?? CGColor(red: r, green: g, blue: b, alpha: aVal)
        blackbodyCache[key] = color
        return color
    }
}

enum SlingshotLaunchpadGeometry {
    static let handleSize = CGSize(width: 72.0, height: 22.0)

    static func ringRadius(for readyRadius: CGFloat) -> CGFloat {
        max(readyRadius + 13.0, 42.0)
    }

    static func handleRect(launchPoint: CGPoint, readyRadius: CGFloat, bounds: CGRect) -> CGRect {
        let ringR = ringRadius(for: readyRadius)
        let w = handleSize.width
        let h = handleSize.height
        var y = launchPoint.y + ringR + 10.0
        if y + h > bounds.maxY - 12.0 {
            y = launchPoint.y - ringR - h - 10.0
        }
        let minX = bounds.minX + 8.0
        let maxX = bounds.maxX - w - 8.0
        let x = maxX >= minX ? min(max(launchPoint.x - w * 0.5, minX), maxX) : (launchPoint.x - w * 0.5)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

// MARK: - Split Overlay Views (Static / Trails / Interactive)

struct StarStageOverlaySnapshotTypes {
    struct TrailSnapshot: Equatable {
        let id: String
        let accentHex: String
        let points: [CGPoint]
    }

    struct FocusRingSnapshot: Equatable {
        let center: CGPoint
        let radius: CGFloat
        let mass: CGFloat
        let accentHex: String
    }

    struct GravityWellSnapshot: Equatable {
        let center: CGPoint
        let radius: CGFloat
        let mass: CGFloat
        let accentHex: String
    }

    struct LaunchpadSnapshot: Equatable {
        let launchPoint: CGPoint
        let readyRadius: CGFloat
        let queueDirX: CGFloat
        let queueSlotCenters: [CGPoint]
        let handleRect: CGRect
        let isHandleHovered: Bool
        let isHandleDragging: Bool
        let hasReadyBody: Bool
    }

    struct SlingshotAimSnapshot: Equatable {
        let origin: CGPoint
        let current: CGPoint
        let accentHex: String
    }

    struct FlightDistanceSnapshot: Equatable {
        let id: String
        let center: CGPoint
        let radius: CGFloat
        let distanceKmText: String
        let accentHex: String
        let isReturning: Bool
    }

    struct OffScreenIndicatorSnapshot: Equatable {
        let id: String
        let edgePoint: CGPoint
        let direction: CGVector
        let accentHex: String
        let offScreenDistance: CGFloat
        let distanceKmText: String
    }

    struct DebrisSnapshot: Equatable {
        let position: CGPoint
        let velocity: CGVector
        let radius: CGFloat
        let accentHex: String
        let alpha: CGFloat
        let heat: CGFloat
        let isDust: Bool
        let trail: [CGPoint]
        let spinAngle: CGFloat
        let shapeSeed: UInt32
    }

    struct ShockwaveSnapshot: Equatable {
        let center: CGPoint
        let radius: CGFloat
        let accentHex: String
        let alpha: CGFloat
        let lineWidth: CGFloat
        let rotation: CGFloat
    }

    struct PlasmaCloudSnapshot: Equatable {
        let center: CGPoint
        let radius: CGFloat
        let accentHex: String
        let alpha: CGFloat
        let heat: CGFloat
        let rotation: CGFloat
        let isFlash: Bool
    }

    struct PlasmaBridgeSnapshot: Equatable {
        let from: CGPoint
        let to: CGPoint
        let control: CGPoint
        let accentHex: String
        let intensity: CGFloat
        let phase: CGFloat
    }

    struct RelativisticJetSnapshot: Equatable {
        let origin: CGPoint
        let axisAngle: CGFloat
        let length: CGFloat
        let coreWidth: CGFloat
        let accentHex: String
        let intensity: CGFloat
    }

    struct CometTailSnapshot: Equatable {
        let origin: CGPoint
        let direction: CGVector
        let velocityDir: CGVector
        let length: CGFloat
        let bodyRadius: CGFloat
        let accentHex: String
        let intensity: CGFloat
    }

    struct BridgeFlareSnapshot: Equatable {
        let point: CGPoint
        let accentHex: String
        let intensity: CGFloat
        let phase: CGFloat
    }
}

/// Plain GPU-composited `CALayer` circle pool for lightweight explosion particles only.
/// Uses standard alpha compositing (no `compositingFilter`, no `draw(_:)`, no FBM textures).
final class StarParticleOverlayView: NSView {
    private var particlePool: [CALayer] = []
    private var activeCount: Int = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(stageOrigin: CGPoint, particles: [StarDebrisFragment]) {
        if particles.isEmpty && activeCount == 0 {
            return
        }
        guard let rootLayer = layer else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let ox = stageOrigin.x
        let oy = stageOrigin.y
        var usedCount = 0

        for frag in particles where frag.alpha > 0.01 {
            let dot: CALayer
            if usedCount < particlePool.count {
                dot = particlePool[usedCount]
            } else {
                let created = CALayer()
                created.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                rootLayer.addSublayer(created)
                particlePool.append(created)
                dot = created
            }
            usedCount += 1
            let r = frag.isDust ? max(1.4, frag.radius) : max(2.2, frag.radius * 0.95)
            let d = r * 2.0
            dot.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            dot.cornerRadius = r
            dot.position = CGPoint(x: frag.position.x - ox, y: frag.position.y - oy)
            dot.backgroundColor = StarOverlayColorCache.blackbodyColor(heat: frag.heat, accentHex: frag.accentHex, alpha: 1.0)
            dot.opacity = Float(min(max(frag.alpha, 0), 1))
            if dot.isHidden {
                dot.isHidden = false
            }
        }

        if usedCount < activeCount {
            for i in usedCount..<activeCount {
                particlePool[i].isHidden = true
            }
        }
        activeCount = usedCount
    }
}

/// Low-frequency backdrop overlay: multi-system boundaries, gravity-well contours,
/// and the arcade slingshot launchpad + waiting queue track.
final class StarStaticOverlayView: NSView {
    struct State: Equatable {
        var stageOrigin: CGPoint = .zero
        var showSystemBoundaries: Bool = false
        var systemRegions: [StarSystemRegion] = []
        var highlightedSystemID: String?
        var gravityWells: [StarStageOverlaySnapshotTypes.GravityWellSnapshot] = []
        var launchpad: StarStageOverlaySnapshotTypes.LaunchpadSnapshot?
        var recommendedTrajectory: RecommendedSlingshotTrajectory?
    }

    private var state = State()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(state newState: State) {
        guard newState != state else { return }
        state = newState
        needsDisplay = true
    }

    private func toStage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - state.stageOrigin.x, y: p.y - state.stageOrigin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        // 1. Multi-system territory halos & group title pills
        if state.showSystemBoundaries {
            for region in state.systemRegions {
                let c = toStage(region.center)
                let rx = max(region.radiusX * 0.90, 44.0)
                let ry = max(region.radiusY * 0.90, 44.0)
                let isHighlighted = (state.highlightedSystemID == region.id)
                let baseColor = StarOverlayColorCache.cgColor(for: region.accentHex)
                let envRect = CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)

                cg.setFillColor(baseColor.copy(alpha: isHighlighted ? 0.09 : 0.04) ?? baseColor)
                cg.fillEllipse(in: envRect)

                cg.setStrokeColor(baseColor.copy(alpha: isHighlighted ? 0.48 : 0.22) ?? baseColor)
                cg.setLineWidth(isHighlighted ? 1.4 : 1.0)
                cg.setLineDash(phase: 0, lengths: [5.0, 5.0])
                cg.strokeEllipse(in: envRect)
                cg.setLineDash(phase: 0, lengths: [])

                if !region.title.isEmpty {
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                        .foregroundColor: NSColor.white.withAlphaComponent(isHighlighted ? 0.98 : 0.86)
                    ]
                    let attrStr = NSAttributedString(string: region.title, attributes: attrs)
                    let textSize = attrStr.size()
                    let padX: CGFloat = 8.0
                    let padY: CGFloat = 3.0
                    let pillW = textSize.width + padX * 2
                    let pillH = textSize.height + padY * 2
                    let pillRect = CGRect(
                        x: c.x - pillW * 0.5,
                        y: c.y + ry - pillH * 0.5,
                        width: pillW,
                        height: pillH
                    )
                    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
                    cg.setFillColor(NSColor.black.withAlphaComponent(isHighlighted ? 0.62 : 0.46).cgColor)
                    cg.addPath(pillPath)
                    cg.fillPath()
                    cg.setStrokeColor(baseColor.copy(alpha: isHighlighted ? 0.60 : 0.34) ?? baseColor)
                    cg.setLineWidth(0.75)
                    cg.addPath(pillPath)
                    cg.strokePath()

                    NSGraphicsContext.saveGraphicsState()
                    attrStr.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
        }

        // 2. Concentric gravity-well contour rings + subtle "引力井" label for Slingshot Mode anchors
        if !state.gravityWells.isEmpty {
            let wellLabelAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.0, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.84)
            ]
            let wellLabel = NSAttributedString(string: "引力井", attributes: wellLabelAttrs)
            let wellLabelSize = wellLabel.size()
            let wellPadX: CGFloat = 6.0
            let wellPadY: CGFloat = 2.0
            let wellPillW = wellLabelSize.width + wellPadX * 2.0
            let wellPillH = wellLabelSize.height + wellPadY * 2.0

            for well in state.gravityWells {
                let c = toStage(well.center)
                let baseColor = StarOverlayColorCache.cgColor(for: well.accentHex)
                let reach = min(210.0, max(well.radius * 1.4, CGFloat(log10(Double(max(well.mass, 1.0)) + 1.0)) * 68.0))
                let alphas: [CGFloat] = [0.24, 0.13]
                for (i, alpha) in alphas.enumerated() {
                    let frac = CGFloat(i + 1) / 2.0
                    let r = well.radius * 0.95 + reach * frac
                    let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                    cg.setStrokeColor(baseColor.copy(alpha: alpha) ?? baseColor)
                    cg.setLineWidth(i == 0 ? 1.2 : 0.85)
                    cg.setLineDash(phase: 0, lengths: [4.0, 6.0])
                    cg.strokeEllipse(in: rect)
                }
                cg.setLineDash(phase: 0, lengths: [])

                let pillRect = CGRect(
                    x: c.x - wellPillW * 0.5,
                    y: c.y + well.radius + 10.0,
                    width: wellPillW,
                    height: wellPillH
                )
                let pillPath = CGPath(roundedRect: pillRect, cornerWidth: wellPillH * 0.5, cornerHeight: wellPillH * 0.5, transform: nil)
                cg.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
                cg.addPath(pillPath)
                cg.fillPath()
                cg.setStrokeColor(baseColor.copy(alpha: 0.42) ?? baseColor)
                cg.setLineWidth(0.75)
                cg.addPath(pillPath)
                cg.strokePath()

                NSGraphicsContext.saveGraphicsState()
                wellLabel.draw(at: NSPoint(x: pillRect.minX + wellPadX, y: pillRect.minY + wellPadY))
                NSGraphicsContext.restoreGraphicsState()
            }
            cg.setLineDash(phase: 0, lengths: [])
        }

        // 2b. Recommended fastest slingshot trajectory guide & optimal pull target
        if state.launchpad != nil, let rec = state.recommendedTrajectory, rec.path.count >= 2 {
            let goldColor = StarOverlayColorCache.cgColor(for: "#FFD166")
            let stagePath = rec.path.map { toStage($0) }

            cg.setStrokeColor(goldColor.copy(alpha: 0.45) ?? goldColor)
            cg.setLineWidth(1.75)
            cg.setLineDash(phase: 0, lengths: [6.0, 5.0])
            cg.move(to: stagePath[0])
            for pt in stagePath.dropFirst() {
                cg.addLine(to: pt)
            }
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])

            // 2-3 directional chevrons along the recommended curve
            let chevronFracs: [Double] = [0.22, 0.48, 0.74]
            cg.setStrokeColor(goldColor.copy(alpha: 0.68) ?? goldColor)
            cg.setLineWidth(1.6)
            for frac in chevronFracs {
                let idx = min(stagePath.count - 1, max(1, Int((Double(stagePath.count - 1) * frac).rounded())))
                let prev = stagePath[idx - 1]
                let cur = stagePath[idx]
                let dx = cur.x - prev.x
                let dy = cur.y - prev.y
                let len = hypot(dx, dy)
                guard len > 1e-3 else { continue }
                let ux = dx / len
                let uy = dy / len
                let px = -uy
                let py = ux
                let head: CGFloat = 6.5
                cg.move(to: CGPoint(x: cur.x - ux * head + px * head * 0.6, y: cur.y - uy * head + py * head * 0.6))
                cg.addLine(to: cur)
                cg.addLine(to: CGPoint(x: cur.x - ux * head - px * head * 0.6, y: cur.y - uy * head - py * head * 0.6))
            }
            cg.strokePath()

            // Subtle pull-back guide line from launchPoint to suggestedPullPoint
            let lpStage = toStage(rec.launchPoint)
            let pullStage = toStage(rec.suggestedPullPoint)
            cg.setStrokeColor(goldColor.copy(alpha: 0.42) ?? goldColor)
            cg.setLineWidth(1.3)
            cg.setLineDash(phase: 0, lengths: [3.5, 4.0])
            cg.move(to: lpStage)
            cg.addLine(to: pullStage)
            cg.strokePath()

            // Dashed target ring at suggestedPullPoint
            let pullR: CGFloat = 12.0
            let pullRect = CGRect(x: pullStage.x - pullR, y: pullStage.y - pullR, width: pullR * 2.0, height: pullR * 2.0)
            cg.setFillColor(goldColor.copy(alpha: 0.12) ?? goldColor)
            cg.fillEllipse(in: pullRect)
            cg.setStrokeColor(goldColor.copy(alpha: 0.78) ?? goldColor)
            cg.setLineWidth(1.4)
            cg.setLineDash(phase: 0, lengths: [3.5, 3.0])
            cg.strokeEllipse(in: pullRect)
            cg.setLineDash(phase: 0, lengths: [])

            // Compact "最快建议" pill beside suggestedPullPoint
            let recAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.0, weight: .semibold),
                .foregroundColor: NSColor(srgbRed: 1.0, green: 0.88, blue: 0.52, alpha: 0.96)
            ]
            let recLabel = NSAttributedString(string: "最快建议", attributes: recAttrs)
            let recSize = recLabel.size()
            let padX: CGFloat = 6.0
            let padY: CGFloat = 2.0
            let pillW = recSize.width + padX * 2.0
            let pillH = recSize.height + padY * 2.0
            let offsetX: CGFloat = (pullStage.x <= lpStage.x) ? -(pullR + 6.0 + pillW) : (pullR + 6.0)
            let pillRect = CGRect(
                x: pullStage.x + offsetX,
                y: pullStage.y - pillH * 0.5,
                width: pillW,
                height: pillH
            )
            let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
            cg.setFillColor(NSColor.black.withAlphaComponent(0.58).cgColor)
            cg.addPath(pillPath)
            cg.fillPath()
            cg.setStrokeColor(goldColor.copy(alpha: 0.52) ?? goldColor)
            cg.setLineWidth(0.8)
            cg.addPath(pillPath)
            cg.strokePath()

            NSGraphicsContext.saveGraphicsState()
            recLabel.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
            NSGraphicsContext.restoreGraphicsState()
        }

        // 3. Arcade slingshot launchpad, waiting queue track & movable handle pill
        if let pad = state.launchpad {
            let lp = toStage(pad.launchPoint)
            let ringR = SlingshotLaunchpadGeometry.ringRadius(for: pad.readyRadius)
            let cyanColor = StarOverlayColorCache.cgColor(for: "#7CE8FF")
            let highlighted = pad.isHandleHovered || pad.isHandleDragging

            // 3a. Waiting queue rail & circular slot sockets (grouped by row for wrapped lines)
            if !pad.queueSlotCenters.isEmpty {
                let stageSlots = pad.queueSlotCenters.map { toStage($0) }
                var rows: [[CGPoint]] = []
                for pt in stageSlots {
                    if let lastRow = rows.last, let lastPt = lastRow.last, abs(pt.y - lastPt.y) < 16.0 {
                        rows[rows.count - 1].append(pt)
                    } else {
                        rows.append([pt])
                    }
                }

                // Rail pill under each row
                for row in rows {
                    let minX = row.map(\.x).min() ?? lp.x
                    let maxX = row.map(\.x).max() ?? lp.x
                    let railY = row[0].y
                    let railPadX: CGFloat = 24.0
                    let railHalfH: CGFloat = 20.0
                    let railRect = CGRect(
                        x: minX - railPadX,
                        y: railY - railHalfH,
                        width: (maxX - minX) + railPadX * 2.0,
                        height: railHalfH * 2.0
                    )
                    let railPath = CGPath(roundedRect: railRect, cornerWidth: railHalfH, cornerHeight: railHalfH, transform: nil)
                    cg.setFillColor(NSColor.black.withAlphaComponent(0.20).cgColor)
                    cg.addPath(railPath)
                    cg.fillPath()
                    cg.setStrokeColor(cyanColor.copy(alpha: 0.16) ?? cyanColor)
                    cg.setLineWidth(1.0)
                    cg.setLineDash(phase: 0, lengths: [4.0, 5.0])
                    cg.addPath(railPath)
                    cg.strokePath()
                }
                cg.setLineDash(phase: 0, lengths: [])

                // Subtle circular socket dot under each waiting slot
                for pt in stageSlots {
                    let r: CGFloat = 7.0
                    let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2.0, height: r * 2.0)
                    cg.setStrokeColor(cyanColor.copy(alpha: 0.28) ?? cyanColor)
                    cg.setLineWidth(1.0)
                    cg.strokeEllipse(in: rect)
                }

                // 3b. Separation corridor guide line & two forward chevrons from front slot -> launchpad
                let firstSlot = stageSlots[0]
                let toLaunchX = -pad.queueDirX
                let startX = firstSlot.x + toLaunchX * 28.0
                let endX = lp.x - toLaunchX * (ringR + 10.0)
                if (endX - startX) * toLaunchX > 18.0 {
                    cg.setStrokeColor(cyanColor.copy(alpha: 0.28) ?? cyanColor)
                    cg.setLineWidth(1.2)
                    cg.setLineDash(phase: 0, lengths: [3.0, 5.0])
                    cg.move(to: CGPoint(x: startX, y: lp.y))
                    cg.addLine(to: CGPoint(x: endX, y: lp.y))
                    cg.strokePath()
                    cg.setLineDash(phase: 0, lengths: [])

                    let midX = (startX + endX) * 0.5
                    let chevronOffsets: [CGFloat] = [-7.0, 6.0]
                    cg.setStrokeColor(cyanColor.copy(alpha: 0.56) ?? cyanColor)
                    cg.setLineWidth(1.6)
                    for off in chevronOffsets {
                        let cx = midX + toLaunchX * off
                        cg.move(to: CGPoint(x: cx - toLaunchX * 5.0, y: lp.y - 5.0))
                        cg.addLine(to: CGPoint(x: cx + toLaunchX * 2.5, y: lp.y))
                        cg.addLine(to: CGPoint(x: cx - toLaunchX * 5.0, y: lp.y + 5.0))
                    }
                    cg.strokePath()
                }
            }

            // 3c. Launchpad socket disc, outer glow ring, inner dashed ring & 4 cardinal ticks
            let discRect = CGRect(x: lp.x - ringR, y: lp.y - ringR, width: ringR * 2.0, height: ringR * 2.0)
            cg.setFillColor(NSColor.black.withAlphaComponent(highlighted ? 0.28 : 0.20).cgColor)
            cg.fillEllipse(in: discRect)

            cg.setStrokeColor(cyanColor.copy(alpha: highlighted ? 0.85 : (pad.hasReadyBody ? 0.55 : 0.38)) ?? cyanColor)
            cg.setLineWidth(highlighted ? 2.0 : 1.5)
            cg.strokeEllipse(in: discRect)

            let innerR = ringR * 0.78
            let innerRect = CGRect(x: lp.x - innerR, y: lp.y - innerR, width: innerR * 2.0, height: innerR * 2.0)
            cg.setStrokeColor(cyanColor.copy(alpha: highlighted ? 0.45 : 0.24) ?? cyanColor)
            cg.setLineWidth(1.0)
            cg.setLineDash(phase: 0, lengths: [4.0, 4.0])
            cg.strokeEllipse(in: innerRect)
            cg.setLineDash(phase: 0, lengths: [])

            let tickInner = ringR - 4.5
            let tickOuter = ringR + 4.5
            cg.setStrokeColor(cyanColor.copy(alpha: highlighted ? 0.85 : 0.52) ?? cyanColor)
            cg.setLineWidth(1.4)
            let ticks: [(CGFloat, CGFloat)] = [(1, 0), (-1, 0), (0, 1), (0, -1)]
            for (tx, ty) in ticks {
                cg.move(to: CGPoint(x: lp.x + tx * tickInner, y: lp.y + ty * tickInner))
                cg.addLine(to: CGPoint(x: lp.x + tx * tickOuter, y: lp.y + ty * tickOuter))
            }
            cg.strokePath()

            // 3d. Tactile "发射点" move handle pill with 6-dot grip icon
            let hRect = CGRect(
                origin: toStage(pad.handleRect.origin),
                size: pad.handleRect.size
            )
            let hPath = CGPath(roundedRect: hRect, cornerWidth: hRect.height * 0.5, cornerHeight: hRect.height * 0.5, transform: nil)
            cg.setFillColor(NSColor.black.withAlphaComponent(highlighted ? 0.74 : 0.56).cgColor)
            cg.addPath(hPath)
            cg.fillPath()
            cg.setStrokeColor(cyanColor.copy(alpha: highlighted ? 0.88 : 0.42) ?? cyanColor)
            cg.setLineWidth(highlighted ? 1.2 : 0.9)
            cg.addPath(hPath)
            cg.strokePath()

            // 6-dot grip icon (2 columns × 3 rows)
            let dotColor = NSColor.white.withAlphaComponent(highlighted ? 0.92 : 0.65).cgColor
            cg.setFillColor(dotColor)
            let gripStartX = hRect.minX + 10.5
            let gripCenterY = hRect.midY
            for col in 0..<2 {
                for row in -1...1 {
                    let gx = gripStartX + CGFloat(col) * 3.6
                    let gy = gripCenterY + CGFloat(row) * 3.4
                    cg.fillEllipse(in: CGRect(x: gx - 1.0, y: gy - 1.0, width: 2.0, height: 2.0))
                }
            }

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.0, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(highlighted ? 0.98 : 0.86)
            ]
            let label = NSAttributedString(string: "发射点", attributes: attrs)
            let labelSize = label.size()
            let labelX = hRect.minX + 21.0 + max(0, (hRect.width - 28.0 - labelSize.width) * 0.5)
            let labelY = hRect.midY - labelSize.height * 0.5
            NSGraphicsContext.saveGraphicsState()
            label.draw(at: NSPoint(x: labelX, y: labelY))
            NSGraphicsContext.restoreGraphicsState()
        }

        cg.restoreGState()
    }
}

/// Batched orbital/flight trail overlay with dirty-rect invalidation and revision gating.
final class StarTrailsOverlayView: NSView {
    private var stageOrigin: CGPoint = .zero
    private var showTrails: Bool = true
    private var trails: [StarStageOverlaySnapshotTypes.TrailSnapshot] = []
    private var lastRevision: UInt64 = .max
    private var lastShowTrails: Bool = true
    private var lastDirtyRect: CGRect?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        stageOrigin: CGPoint,
        showTrails: Bool,
        revision: UInt64,
        trailsProvider: () -> [StarStageOverlaySnapshotTypes.TrailSnapshot]
    ) {
        let originChanged = abs(self.stageOrigin.x - stageOrigin.x) > 0.1 || abs(self.stageOrigin.y - stageOrigin.y) > 0.1
        guard originChanged || showTrails != lastShowTrails || revision != lastRevision else { return }

        self.stageOrigin = stageOrigin
        self.showTrails = showTrails
        self.lastShowTrails = showTrails
        self.lastRevision = revision
        self.trails = showTrails ? trailsProvider() : []

        let curBounds = computeContentBounds()
        let invalidateRect: CGRect?
        switch (lastDirtyRect, curBounds) {
        case let (prev?, cur?): invalidateRect = prev.union(cur)
        case let (prev?, nil): invalidateRect = prev
        case let (nil, cur?): invalidateRect = cur
        case (nil, nil): invalidateRect = nil
        }
        lastDirtyRect = curBounds
        if let rect = invalidateRect?.intersection(bounds), !rect.isNull, !rect.isEmpty {
            setNeedsDisplay(rect)
        }
    }

    private func computeContentBounds() -> CGRect? {
        guard showTrails else { return nil }
        var minX: CGFloat = .infinity
        var minY: CGFloat = .infinity
        var maxX: CGFloat = -.infinity
        var maxY: CGFloat = -.infinity
        var found = false
        for trail in trails where trail.points.count >= 2 {
            for pt in trail.points {
                let sx = pt.x - stageOrigin.x
                let sy = pt.y - stageOrigin.y
                if sx < minX { minX = sx }
                if sx > maxX { maxX = sx }
                if sy < minY { minY = sy }
                if sy > maxY { maxY = sy }
                found = true
            }
        }
        guard found else { return nil }
        return CGRect(x: minX - 6.0, y: minY - 6.0, width: (maxX - minX) + 12.0, height: (maxY - minY) + 12.0)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard showTrails, let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        let buckets = 4
        let ox = stageOrigin.x
        let oy = stageOrigin.y

        for trail in trails where trail.points.count >= 2 {
            let baseColor = StarOverlayColorCache.cgColor(for: trail.accentHex)
            let count = trail.points.count
            let segCount = count - 1
            for bucket in 0..<buckets {
                let startSeg = (segCount * bucket) / buckets
                let endSeg = (segCount * (bucket + 1)) / buckets
                if endSeg <= startSeg { continue }

                let path = CGMutablePath()
                path.move(to: CGPoint(x: trail.points[startSeg].x - ox, y: trail.points[startSeg].y - oy))
                for idx in (startSeg + 1)...endSeg {
                    path.addLine(to: CGPoint(x: trail.points[idx].x - ox, y: trail.points[idx].y - oy))
                }
                let midFrac = CGFloat(startSeg + endSeg) / (2.0 * CGFloat(max(1, segCount)))
                cg.addPath(path)
                cg.setStrokeColor(baseColor.copy(alpha: 0.36 * midFrac * midFrac + 0.03) ?? baseColor)
                cg.setLineWidth(0.55 + 1.15 * midFrac)
                cg.strokePath()
            }
        }

        cg.restoreGState()
    }
}

/// Interactive overlay: hover/drag gravity ring, rubber-band aim vector,
/// predicted Keplerian/slingshot path, and off-screen return chevrons.
final class StarInteractiveOverlayView: NSView {
    struct State: Equatable {
        var stageOrigin: CGPoint = .zero
        var focusRing: StarStageOverlaySnapshotTypes.FocusRingSnapshot?
        var predictedPath: [CGPoint] = []
        var predictedAccentHex: String = "#FFFFFF"
        var slingshotAim: StarStageOverlaySnapshotTypes.SlingshotAimSnapshot?
        var offScreenIndicators: [StarStageOverlaySnapshotTypes.OffScreenIndicatorSnapshot] = []
        var flightDistances: [StarStageOverlaySnapshotTypes.FlightDistanceSnapshot] = []
        var recommendedPullMatchedPoint: CGPoint?
    }

    private var state = State()
    private var lastDirtyRect: CGRect?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(state newState: State) {
        guard newState != state else { return }
        state = newState
        let curBounds = computeContentBounds()
        let invalidateRect: CGRect?
        switch (lastDirtyRect, curBounds) {
        case let (prev?, cur?): invalidateRect = prev.union(cur)
        case let (prev?, nil): invalidateRect = prev
        case let (nil, cur?): invalidateRect = cur
        case (nil, nil): invalidateRect = nil
        }
        lastDirtyRect = curBounds
        if let rect = invalidateRect?.intersection(bounds), !rect.isNull, !rect.isEmpty {
            setNeedsDisplay(rect)
        }
    }

    private func toStage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - state.stageOrigin.x, y: p.y - state.stageOrigin.y)
    }

    private func computeContentBounds() -> CGRect? {
        var result: CGRect = .null

        func include(_ rect: CGRect) {
            result = result.isNull ? rect : result.union(rect)
        }

        if let ring = state.focusRing {
            let c = toStage(ring.center)
            let reach = min(280.0, max(ring.radius * 1.45, CGFloat(log10(Double(max(ring.mass, 1.0)) + 1.0)) * 96.0))
            let maxR = ring.radius * 0.9 + reach + 8.0
            include(CGRect(x: c.x - maxR, y: c.y - maxR, width: maxR * 2, height: maxR * 2))
        }

        if state.predictedPath.count >= 2 {
            var minX: CGFloat = .infinity
            var minY: CGFloat = .infinity
            var maxX: CGFloat = -.infinity
            var maxY: CGFloat = -.infinity
            for pt in state.predictedPath {
                let s = toStage(pt)
                if s.x < minX { minX = s.x }
                if s.x > maxX { maxX = s.x }
                if s.y < minY { minY = s.y }
                if s.y > maxY { maxY = s.y }
            }
            include(CGRect(x: minX - 8, y: minY - 8, width: (maxX - minX) + 16, height: (maxY - minY) + 16))
        }

        if let aim = state.slingshotAim {
            let o = toStage(aim.origin)
            let cur = toStage(aim.current)
            let vx = o.x - cur.x
            let vy = o.y - cur.y
            let pullLen = hypot(vx, vy)
            let tipLen = min(110.0, pullLen * 0.72)
            let ux = pullLen > 1e-4 ? vx / pullLen : 0
            let uy = pullLen > 1e-4 ? vy / pullLen : 0
            let tip = CGPoint(x: o.x + ux * tipLen, y: o.y + uy * tipLen)
            let minX = min(o.x, cur.x, tip.x) - 18
            let maxX = max(o.x, cur.x, tip.x) + 18
            let minY = min(o.y, cur.y, tip.y) - 18
            let maxY = max(o.y, cur.y, tip.y) + 18
            include(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
        }

        for ind in state.offScreenIndicators {
            let p = toStage(ind.edgePoint)
            include(CGRect(x: p.x - 104, y: p.y - 44, width: 208, height: 88))
        }

        for item in state.flightDistances {
            let c = toStage(item.center)
            let topY = c.y + item.radius + 13.0
            include(CGRect(x: c.x - 66, y: topY - 14, width: 132, height: 32))
        }

        if let snapPt = state.recommendedPullMatchedPoint {
            let p = toStage(snapPt)
            include(CGRect(x: p.x - 28, y: p.y - 28, width: 56, height: 56))
        }

        return result.isNull ? nil : result
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        // 1. Subtle concentric gravitational field rings around hovered/dragged body
        if let ring = state.focusRing {
            let c = toStage(ring.center)
            let baseColor = StarOverlayColorCache.cgColor(for: ring.accentHex)
            let reach = min(280.0, max(ring.radius * 1.45, CGFloat(log10(Double(max(ring.mass, 1.0)) + 1.0)) * 96.0))
            for idx in 1...3 {
                let frac = CGFloat(idx) / 3.0
                let r = ring.radius * 0.9 + reach * frac
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                cg.setStrokeColor(baseColor.copy(alpha: 0.18 * (1.0 - frac * 0.65)) ?? baseColor)
                cg.setLineWidth(idx == 1 ? 1.0 : 0.7)
                cg.setLineDash(phase: 0, lengths: [4.0, 6.0])
                cg.strokeEllipse(in: rect)
            }
            cg.setLineDash(phase: 0, lengths: [])
        }

        // 2. Dotted trajectory preview while dragging/flicking
        if state.predictedPath.count >= 2 {
            let color = StarOverlayColorCache.cgColor(for: state.predictedAccentHex)
            cg.setLineDash(phase: 0, lengths: [4.5, 5.5])
            cg.setLineWidth(1.5)
            cg.setStrokeColor(color.copy(alpha: 0.68) ?? color)
            cg.move(to: toStage(state.predictedPath[0]))
            for pt in state.predictedPath.dropFirst() {
                cg.addLine(to: toStage(pt))
            }
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
        }

        // 3. Slingshot pull-back rubber-band tether and forward launch vector indicator
        if let aim = state.slingshotAim {
            let o = toStage(aim.origin)
            let cur = toStage(aim.current)
            let color = StarOverlayColorCache.cgColor(for: aim.accentHex)

            cg.setStrokeColor(color.copy(alpha: 0.55) ?? color)
            cg.setLineWidth(2.0)
            cg.setLineDash(phase: 0, lengths: [4.0, 3.0])
            cg.move(to: o)
            cg.addLine(to: cur)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])

            let originRect = CGRect(x: o.x - 6.0, y: o.y - 6.0, width: 12.0, height: 12.0)
            cg.setStrokeColor(color.copy(alpha: 0.75) ?? color)
            cg.setLineWidth(1.5)
            cg.strokeEllipse(in: originRect)

            let vx = o.x - cur.x
            let vy = o.y - cur.y
            let pullLen = hypot(vx, vy)
            if pullLen >= 18.0 {
                let ux = vx / pullLen
                let uy = vy / pullLen
                let tipLen = min(110.0, pullLen * 0.72)
                let tip = CGPoint(x: o.x + ux * tipLen, y: o.y + uy * tipLen)
                cg.setStrokeColor(color.copy(alpha: 0.82) ?? color)
                cg.setLineWidth(2.0)
                cg.move(to: o)
                cg.addLine(to: tip)
                cg.strokePath()

                let headLen: CGFloat = 8.0
                let px = -uy
                let py = ux
                cg.move(to: CGPoint(x: tip.x - ux * headLen + px * headLen * 0.55, y: tip.y - uy * headLen + py * headLen * 0.55))
                cg.addLine(to: tip)
                cg.addLine(to: CGPoint(x: tip.x - ux * headLen - px * headLen * 0.55, y: tip.y - uy * headLen - py * headLen * 0.55))
                cg.strokePath()
            }
        }

        // 3b. Optimal-pull alignment snap glow
        if let snapPt = state.recommendedPullMatchedPoint {
            let p = toStage(snapPt)
            let matchColor = StarOverlayColorCache.cgColor(for: "#5CE6A0")
            let r: CGFloat = 16.0
            let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2.0, height: r * 2.0)
            cg.setFillColor(matchColor.copy(alpha: 0.16) ?? matchColor)
            cg.fillEllipse(in: rect)
            cg.setStrokeColor(matchColor.copy(alpha: 0.92) ?? matchColor)
            cg.setLineWidth(2.0)
            cg.strokeEllipse(in: rect)
        }

        // 4. Live km distance telemetry pills above active flying/returning projectiles
        let telemetryFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
        for item in state.flightDistances {
            let c = toStage(item.center)
            let text = item.isReturning ? "返航 · \(item.distanceKmText)" : item.distanceKmText
            let attrs: [NSAttributedString.Key: Any] = [
                .font: telemetryFont,
                .foregroundColor: NSColor.white.withAlphaComponent(0.95)
            ]
            let attrStr = NSAttributedString(string: text, attributes: attrs)
            let size = attrStr.size()
            let padX: CGFloat = 6.5
            let padY: CGFloat = 2.0
            let pillW = size.width + padX * 2.0
            let pillH = size.height + padY * 2.0
            let pillRect = CGRect(
                x: c.x - pillW * 0.5,
                y: c.y + item.radius + 13.0,
                width: pillW,
                height: pillH
            )
            let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
            let accent = StarOverlayColorCache.cgColor(for: item.accentHex)
            cg.setFillColor(NSColor.black.withAlphaComponent(0.62).cgColor)
            cg.addPath(pillPath)
            cg.fillPath()
            cg.setStrokeColor(accent.copy(alpha: item.isReturning ? 0.36 : 0.48) ?? accent)
            cg.setLineWidth(0.8)
            cg.addPath(pillPath)
            cg.strokePath()

            NSGraphicsContext.saveGraphicsState()
            attrStr.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
            NSGraphicsContext.restoreGraphicsState()
        }

        // 5. Off-screen return indicators + distance pills along desktop edges in Slingshot Mode
        for ind in state.offScreenIndicators {
            let p = toStage(ind.edgePoint)
            let color = StarOverlayColorCache.cgColor(for: ind.accentHex)
            let dLen = max(hypot(ind.direction.dx, ind.direction.dy), 1e-4)
            let ux = ind.direction.dx / dLen
            let uy = ind.direction.dy / dLen
            let px = -uy
            let py = ux

            let haloR: CGFloat = 11.0
            cg.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            cg.fillEllipse(in: CGRect(x: p.x - haloR, y: p.y - haloR, width: haloR * 2, height: haloR * 2))
            cg.setStrokeColor(color.copy(alpha: 0.85) ?? color)
            cg.setLineWidth(1.4)
            cg.strokeEllipse(in: CGRect(x: p.x - haloR, y: p.y - haloR, width: haloR * 2, height: haloR * 2))

            let dotR: CGFloat = 3.5
            cg.setFillColor(color.copy(alpha: 0.95) ?? color)
            cg.fillEllipse(in: CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2))

            let tip = CGPoint(x: p.x + ux * 16.5, y: p.y + uy * 16.5)
            let wingBack = CGPoint(x: p.x + ux * 11.0, y: p.y + uy * 11.0)
            cg.setStrokeColor(color.copy(alpha: 0.92) ?? color)
            cg.setLineWidth(1.8)
            cg.move(to: CGPoint(x: wingBack.x + px * 4.5, y: wingBack.y + py * 4.5))
            cg.addLine(to: tip)
            cg.addLine(to: CGPoint(x: wingBack.x - px * 4.5, y: wingBack.y - py * 4.5))
            cg.strokePath()

            if !ind.distanceKmText.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: telemetryFont,
                    .foregroundColor: NSColor.white.withAlphaComponent(0.95)
                ]
                let attrStr = NSAttributedString(string: ind.distanceKmText, attributes: attrs)
                let size = attrStr.size()
                let padX: CGFloat = 6.0
                let padY: CGFloat = 2.0
                let pillW = size.width + padX * 2.0
                let pillH = size.height + padY * 2.0
                let anchorX = p.x - ux * 26.0
                let anchorY = p.y - uy * 26.0
                let minX = bounds.minX + 4.0
                let maxX = bounds.maxX - pillW - 4.0
                let minY = bounds.minY + 4.0
                let maxY = bounds.maxY - pillH - 4.0
                let pillX = maxX >= minX ? min(max(anchorX - pillW * 0.5, minX), maxX) : anchorX - pillW * 0.5
                let pillY = maxY >= minY ? min(max(anchorY - pillH * 0.5, minY), maxY) : anchorY - pillH * 0.5
                let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
                let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
                cg.setFillColor(NSColor.black.withAlphaComponent(0.64).cgColor)
                cg.addPath(pillPath)
                cg.fillPath()
                cg.setStrokeColor(color.copy(alpha: 0.52) ?? color)
                cg.setLineWidth(0.8)
                cg.addPath(pillPath)
                cg.strokePath()

                NSGraphicsContext.saveGraphicsState()
                attrStr.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
                NSGraphicsContext.restoreGraphicsState()
            }
        }

        cg.restoreGState()
    }
}
