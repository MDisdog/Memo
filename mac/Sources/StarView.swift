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
            isHighlighted: isHovered || isDragging || isSelected
        )
    }

    var body: some View {
        ZStack {
            if let cgImage = CelestialRenderer.image(for: spec) {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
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
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        hostingView.layer?.shouldRasterize = true
        hostingView.layer?.rasterizationScale = scale
    }

    func isPointInsideBody(_ localPoint: NSPoint) -> Bool {
        let cx = bounds.midX
        let cy = bounds.midY
        let hitR = max(coreDiameter * 0.54, 30.0)
        let dx = localPoint.x - cx
        let dy = localPoint.y - cy
        if (dx * dx + dy * dy) <= (hitR * hitR) {
            return true
        }
        // Also allow grabbing the task by its compact label pill just below the core (AppKit +y up)
        let labelCenterY = cy - (coreDiameter * 0.58 + 10.0)
        let halfW = max(50.0, coreDiameter * 0.85)
        let labelRect = NSRect(x: cx - halfW, y: labelCenterY - 14.0, width: halfW * 2.0, height: 28.0)
        return labelRect.contains(localPoint)
    }

    func applyContent(_ content: StarContentState) {
        coreDiameter = content.diameter
        viewModel.content = content
    }

    func stepVisualScale(isDragging: Bool, isHovered: Bool, dt: CGFloat) {
        let target: CGFloat = isDragging ? 1.09 : (isHovered ? 1.05 : 1.0)
        let blend = 1.0 - exp(-18.0 * dt)
        let next = currentScale + (target - currentScale) * blend
        guard abs(next - currentScale) > 0.001 else { return }
        currentScale = next
        guard let layer else { return }
        let cx = bounds.midX
        let cy = bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, next, next, 1.0)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        layer.transform = t
    }
}

// MARK: - Orbital Trails, Gravitational Field Rings & Trajectory Preview Overlay

final class StarStageOverlayView: NSView {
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

    var stageOrigin: CGPoint = .zero
    var showTrails: Bool = true
    var trails: [TrailSnapshot] = []
    var focusRing: FocusRingSnapshot?
    var predictedPath: [CGPoint] = []
    var predictedAccentHex: String = "#FFFFFF"
    var showSystemBoundaries: Bool = false
    var systemRegions: [StarSystemRegion] = []
    var highlightedSystemID: String?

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

    private func toStage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - stageOrigin.x, y: p.y - stageOrigin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        // 0. Subtle multi-system territory halos & group title pills
        if showSystemBoundaries {
            for region in systemRegions {
                let c = toStage(region.center)
                let rx = max(region.radiusX * 0.90, 44.0)
                let ry = max(region.radiusY * 0.90, 44.0)
                let isHighlighted = (highlightedSystemID == region.id)
                let baseColor = BubbleColor.nsColor(region.accentHex)
                let envRect = CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)

                cg.setFillColor(baseColor.withAlphaComponent(isHighlighted ? 0.09 : 0.04).cgColor)
                cg.fillEllipse(in: envRect)

                cg.setStrokeColor(baseColor.withAlphaComponent(isHighlighted ? 0.48 : 0.22).cgColor)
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
                    cg.setStrokeColor(baseColor.withAlphaComponent(isHighlighted ? 0.60 : 0.34).cgColor)
                    cg.setLineWidth(0.75)
                    cg.addPath(pillPath)
                    cg.strokePath()

                    NSGraphicsContext.saveGraphicsState()
                    attrStr.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
        }

        // 1. Subtle concentric gravitational field rings around hovered/dragged body
        if let ring = focusRing {
            let c = toStage(ring.center)
            let baseColor = BubbleColor.nsColor(ring.accentHex)
            let reach = min(280.0, max(ring.radius * 1.45, CGFloat(log10(Double(max(ring.mass, 1.0)) + 1.0)) * 96.0))
            for idx in 1...3 {
                let frac = CGFloat(idx) / 3.0
                let r = ring.radius * 0.9 + reach * frac
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                cg.setStrokeColor(baseColor.withAlphaComponent(0.18 * (1.0 - frac * 0.65)).cgColor)
                cg.setLineWidth(idx == 1 ? 1.0 : 0.7)
                cg.setLineDash(phase: 0, lengths: [4.0, 6.0])
                cg.strokeEllipse(in: rect)
            }
            cg.setLineDash(phase: 0, lengths: [])
        }

        // 2. Smooth fading orbital trails
        if showTrails {
            for trail in trails where trail.points.count >= 2 {
                let baseColor = BubbleColor.nsColor(trail.accentHex)
                let count = trail.points.count
                for idx in 1..<count {
                    let frac = CGFloat(idx) / CGFloat(count - 1)
                    let p0 = toStage(trail.points[idx - 1])
                    let p1 = toStage(trail.points[idx])
                    cg.move(to: p0)
                    cg.addLine(to: p1)
                    cg.setStrokeColor(baseColor.withAlphaComponent(0.36 * frac * frac).cgColor)
                    cg.setLineWidth(0.5 + 1.15 * frac)
                    cg.strokePath()
                }
            }
        }

        // 3. Dotted Keplerian trajectory preview while dragging/flicking
        if predictedPath.count >= 2 {
            let color = BubbleColor.nsColor(predictedAccentHex)
            cg.setLineDash(phase: 0, lengths: [4.5, 5.5])
            cg.setLineWidth(1.5)
            cg.setStrokeColor(color.withAlphaComponent(0.68).cgColor)
            cg.move(to: toStage(predictedPath[0]))
            for pt in predictedPath.dropFirst() {
                cg.addLine(to: toStage(pt))
            }
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
        }

        cg.restoreGState()
    }
}
