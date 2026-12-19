import AppKit
import QuartzCore
import SwiftUI

// MARK: - Layout Metrics

enum BubbleMetrics {
    /// Transparent margin around every bubble item so ambient drop shadows,
    /// hover lift, and brief impact wobbles never clip.
    static let canvasInset: CGFloat = 24.0

    static func panelDimension(for diameter: CGFloat) -> CGFloat {
        diameter + canvasInset * 2.0
    }

    static func normalizedOpacity(_ opacity: Double) -> Double {
        let lo = BubbleSettings.opacityRange.lowerBound
        let hi = BubbleSettings.opacityRange.upperBound
        let clamped = min(max(opacity, lo), hi)
        return (clamped - lo) / max(hi - lo, 0.001)
    }
}

// MARK: - Bubble Visual State & Persistent ViewModel

struct BubbleRenderState: Equatable {
    var entry: Entry
    var colorHex: String
    var opacity: Double
    var diameter: CGFloat
    var adheredEdge: BubbleEdge?
    var squish: CGFloat = 0
    var impactSquish: CGFloat = 0
    var impactAngle: CGFloat = 0
    var impactNormal: CGVector = .zero
    var isDragging: Bool = false
    var isHovered: Bool = false
    var isSelected: Bool = false
    var isPendingPop: Bool = false
    var displayFields: BubbleDisplayFields = .default
}

/// Content-only state observed by SwiftUI inside `NSHostingView` so continuous 120 Hz
/// physics motion & GPU transforms never trigger SwiftUI view hierarchy rebuilds.
struct BubbleContentState: Equatable {
    var entry: Entry
    var colorHex: String
    var opacity: Double
    var diameter: CGFloat
    var isDragging: Bool
    var isHovered: Bool
    var isSelected: Bool
    var isPendingPop: Bool
    var displayFields: BubbleDisplayFields

    init(from render: BubbleRenderState) {
        self.entry = render.entry
        self.colorHex = render.colorHex
        self.opacity = render.opacity
        self.diameter = render.diameter
        self.isDragging = render.isDragging
        self.isHovered = render.isHovered
        self.isSelected = render.isSelected
        self.isPendingPop = render.isPendingPop
        self.displayFields = render.displayFields
    }
}

@MainActor
final class BubbleViewModel: ObservableObject {
    @Published var content: BubbleContentState

    init(content: BubbleContentState) {
        self.content = content
    }
}

// MARK: - Crystal-Clear Apple Liquid Glass Optical Layers

/// Pure optical glass sphere: procedurally shaded 3D soap-film / Liquid Glass orb
/// with ultra-transparent interior, Beer-Lambert limb depth, thin-film iridescence,
/// lower-right refracted caustic, conformal upper-left window glint, and crisp vector bevels.
struct BubbleOpticalLayers: View {
    let diameter: CGFloat
    let colorHex: String
    let opacity: Double
    let adheredEdge: BubbleEdge?
    let squish: CGFloat
    let isHovered: Bool
    let isDragging: Bool
    var isSelected: Bool = false
    let reduceTransparency: Bool

    @Environment(\.displayScale) private var displayScale

    private var isClearGlass: Bool { BubbleColor.isClear(colorHex) }
    private var tint: Color { BubbleColor.color(colorHex) }

    private var opticsSpec: BubbleOpticsSpec {
        BubbleOpticsSpec(
            diameter: diameter,
            displayScale: displayScale,
            colorHex: colorHex,
            opacity: opacity,
            isHighlighted: isHovered || isDragging || isSelected,
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        ZStack {
            if let cgImage = BubbleOpticsRenderer.image(for: opticsSpec) {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: diameter, height: diameter)
            }
            precisionBevelRim
            if isSelected {
                selectionHaloRing
            }
            if let edge = adheredEdge, squish > 0.10 {
                meniscusContactGlow(for: edge, intensity: squish)
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }

    private var selectionHaloRing: some View {
        let haloTint = isClearGlass ? Color(red: 0.72, green: 0.88, blue: 1.0) : tint
        return ZStack {
            Circle()
                .strokeBorder(haloTint.opacity(0.45), lineWidth: 3.0)
                .blur(radius: 2.0)
            Circle()
                .strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
        }
    }

    /// Razor-sharp Retina vector outer refractive hairline + asymmetric specular rim
    /// synchronized with the 10:30 upper-left key pole (0.647) and 4:45 caustic pole (0.144).
    private var precisionBevelRim: some View {
        let boost = (isHovered || isDragging || isSelected) ? 0.14 : 0.0
        let rimTint = isClearGlass ? Color(red: 0.86, green: 0.94, blue: 1.0) : tint
        return ZStack {
            Circle()
                .strokeBorder(
                    Color(red: 0.04, green: 0.07, blue: 0.14).opacity(reduceTransparency ? 0.18 : 0.11),
                    lineWidth: 0.55
                )

            Circle()
                .inset(by: 0.35)
                .strokeBorder(
                    AngularGradient(
                        stops: [
                            .init(color: .white.opacity(0.24 + boost), location: 0.00),
                            .init(color: .white.opacity(0.88 + boost * 0.6), location: 0.144),
                            .init(color: rimTint.opacity(0.42 + boost), location: 0.27),
                            .init(color: Color(red: 0.72, green: 0.85, blue: 1.0).opacity(0.22 + boost), location: 0.42),
                            .init(color: rimTint.opacity(0.36 + boost), location: 0.54),
                            .init(color: .white.opacity(0.94 + boost * 0.5), location: 0.647),
                            .init(color: Color(red: 0.84, green: 0.94, blue: 1.0).opacity(0.46 + boost), location: 0.76),
                            .init(color: .white.opacity(0.20 + boost), location: 0.90),
                            .init(color: .white.opacity(0.24 + boost), location: 1.00)
                        ],
                        center: .center
                    ),
                    lineWidth: (isHovered || isDragging || isSelected) ? 1.0 : 0.75
                )
        }
    }

    private func meniscusContactGlow(for edge: BubbleEdge, intensity: CGFloat) -> some View {
        let angle: Double = switch edge {
        case .right: 0
        case .bottom: 90
        case .left: 180
        case .top: 270
        }
        return Circle()
            .trim(from: 0.91, to: 1.0)
            .stroke(
                .white.opacity(0.58 * Double(intensity)),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
            .rotationEffect(.degrees(angle + 16))
            .blur(radius: 0.8)
    }
}

// MARK: - High-Contrast Apple Ecosystem Typography Inside Clear Glass

struct BubbleTypographyStack: View {
    let entry: Entry
    let diameter: CGFloat
    var displayFields: BubbleDisplayFields = .default

    private var isHighPriority: Bool { entry.effectivePriority == .high }
    private var showPriorityDot: Bool { displayFields.showPriority && isHighPriority && !entry.done }

    private var eyebrowText: String? {
        guard displayFields.showSubject, diameter >= 80 else { return nil }
        let trimmedSubject = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSubject.isEmpty {
            return trimmedSubject
        }
        if entry.kind == .exam { return "Exam" }
        let type = entry.typeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return type.isEmpty ? nil : type
    }

    private var tagsText: String? {
        guard displayFields.showTags, diameter >= 74 else { return nil }
        let tags = entry.activeTags
        guard let first = tags.first else { return nil }
        return tags.count > 1 ? "\(first) +\(tags.count - 1)" : first
    }

    private var daysUntilDue: Int? {
        guard let due = entry.startsOn else { return nil }
        return DateText.calendar.dateComponents(
            [.day],
            from: DateText.startOfDay(.now),
            to: DateText.startOfDay(due)
        ).day
    }

    private struct DueBadge {
        let text: String
        let isUrgent: Bool
        let isOverdue: Bool
    }

    private var dueBadge: DueBadge? {
        guard let due = entry.startsOn else { return nil }
        guard let days = daysUntilDue else {
            return DueBadge(text: DateText.dueLabel(due), isUrgent: false, isOverdue: false)
        }
        switch days {
        case ..<(-1):
            return DueBadge(text: "\(-days)d overdue", isUrgent: true, isOverdue: true)
        case -1:
            return DueBadge(text: "1d overdue", isUrgent: true, isOverdue: true)
        case 0:
            if let t = DateText.parseTime(entry.time) {
                return DueBadge(text: "Today \(t.formatted(.dateTime.hour().minute()))", isUrgent: true, isOverdue: false)
            }
            return DueBadge(text: "Due today", isUrgent: true, isOverdue: false)
        case 1:
            return DueBadge(text: "Tomorrow", isUrgent: true, isOverdue: false)
        case 2...6:
            return DueBadge(text: "In \(days)d", isUrgent: false, isOverdue: false)
        default:
            return DueBadge(text: DateText.dueLabel(due), isUrgent: false, isOverdue: false)
        }
    }

    private var visibleBadge: DueBadge? {
        guard displayFields.showDueDate, diameter >= 74 else { return nil }
        return dueBadge
    }

    private var isTitleOnly: Bool {
        !showPriorityDot && eyebrowText == nil && visibleBadge == nil && tagsText == nil
    }

    var body: some View {
        VStack(spacing: max(2.5, diameter * 0.034)) {
            if eyebrowText != nil || showPriorityDot {
                HStack(spacing: 4) {
                    if showPriorityDot {
                        Circle()
                            .fill(Color(red: 1.0, green: 0.23, blue: 0.19))
                            .frame(width: max(5.5, diameter * 0.058), height: max(5.5, diameter * 0.058))
                            .overlay(Circle().strokeBorder(.white.opacity(0.82), lineWidth: 0.65))
                            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                            .accessibilityHidden(true)
                    }
                    if let eyebrowText {
                        Text(eyebrowText.uppercased())
                            .font(.system(size: max(8.0, diameter * 0.084), weight: .semibold, design: .default))
                            .tracking(0.45)
                            .foregroundStyle(.white.opacity(0.90))
                            .lineLimit(1)
                            .shadow(color: .black.opacity(0.48), radius: 1.2, x: 0, y: 0.55)
                    }
                }
            }

            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                .font(.system(
                    size: isTitleOnly ? max(11.0, diameter * 0.136) : max(10.5, diameter * 0.128),
                    weight: .semibold,
                    design: .default
                ))
                .multilineTextAlignment(.center)
                .lineLimit(isTitleOnly ? (diameter < 92 ? 2 : 3) : (diameter < 96 ? 2 : 3))
                .minimumScaleFactor(0.74)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.52), radius: 1.1, x: 0, y: 0.6)
                .shadow(color: .black.opacity(0.24), radius: 4.2, x: 0, y: 1.4)

            if let badge = visibleBadge {
                Text(badge.text)
                    .font(.system(size: max(8.0, diameter * 0.088), weight: .medium, design: .default))
                    .foregroundStyle(.white)
                    .padding(.horizontal, max(6.5, diameter * 0.068))
                    .padding(.vertical, max(1.8, diameter * 0.018))
                    .background(badgeBackground(badge), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(badge.isUrgent ? 0.54 : 0.44),
                                        .white.opacity(0.14)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.6
                            )
                    )
                    .shadow(color: .black.opacity(0.26), radius: 1.6, x: 0, y: 0.6)
                    .lineLimit(1)
            }

            if let tagsText {
                Text(tagsText)
                    .font(.system(size: max(7.5, diameter * 0.080), weight: .medium, design: .default))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, max(5.5, diameter * 0.058))
                    .padding(.vertical, max(1.5, diameter * 0.015))
                    .background(Color.black.opacity(0.24), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(.white.opacity(0.28), lineWidth: 0.55)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 1.2, x: 0, y: 0.5)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, diameter * (isTitleOnly ? 0.13 : 0.14))
        .padding(.vertical, diameter * 0.12)
        .frame(width: diameter, height: diameter)
    }

    private func badgeBackground(_ badge: DueBadge) -> Color {
        if badge.isOverdue {
            return Color(red: 0.88, green: 0.16, blue: 0.20).opacity(0.76)
        }
        if badge.isUrgent {
            return Color(red: 0.90, green: 0.46, blue: 0.04).opacity(0.72)
        }
        return Color.black.opacity(0.28)
    }

    var accessibilitySummary: String {
        var items: [String] = ["\(entry.kind.title): \(entry.title)"]
        if entry.isPendingBubblePop {
            items.append("Completed, ready to pierce with wooden stick")
        }
        if !entry.subject.isEmpty { items.append(entry.subject) }
        if let badge = dueBadge { items.append(badge.text) }
        if isHighPriority && !entry.done { items.append("High priority") }
        return items.joined(separator: ", ")
    }
}

// MARK: - Completed Bubble Red Stab Indicator Dot

/// Vivid crimson indicator dot placed on completed pinned bubbles to show they can be pierced
/// by the wooden stick.
struct CompletedStabDotView: View {
    let diameter: CGFloat

    private var dotSize: CGFloat {
        max(12.0, diameter * 0.145)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 1.0, green: 0.23, blue: 0.19).opacity(0.42))
                .frame(width: dotSize * 1.48, height: dotSize * 1.48)
                .blur(radius: 2.6)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.44, blue: 0.38),
                            Color(red: 0.96, green: 0.16, blue: 0.13),
                            Color(red: 0.72, green: 0.06, blue: 0.06)
                        ],
                        center: UnitPoint(x: 0.36, y: 0.32),
                        startRadius: 0.5,
                        endRadius: dotSize * 0.62
                    )
                )
                .frame(width: dotSize, height: dotSize)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.5)
                )
                .overlay(
                    Circle()
                        .fill(Color.white.opacity(0.86))
                        .frame(width: dotSize * 0.24, height: dotSize * 0.24)
                        .offset(x: -dotSize * 0.18, y: -dotSize * 0.18)
                )
                .shadow(color: .black.opacity(0.32), radius: 2.2, y: 1.0)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Persistent SwiftUI Content View

struct BubbleGlassContentView: View {
    @ObservedObject var viewModel: BubbleViewModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let content = viewModel.content
        let typography = BubbleTypographyStack(
            entry: content.entry,
            diameter: content.diameter,
            displayFields: content.displayFields
        )
        ZStack {
            BubbleOpticalLayers(
                diameter: content.diameter,
                colorHex: content.colorHex,
                opacity: content.opacity,
                adheredEdge: nil,
                squish: 0,
                isHovered: content.isHovered,
                isDragging: content.isDragging,
                isSelected: content.isSelected,
                reduceTransparency: reduceTransparency
            )
            typography
            if content.isPendingPop {
                CompletedStabDotView(diameter: content.diameter)
                    .offset(x: content.diameter * 0.27, y: -content.diameter * 0.27)
            }
        }
        .frame(width: content.diameter, height: content.diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(typography.accessibilitySummary)
        .accessibilityHint(content.isPendingPop
            ? "Completed bubble with a red dot. Launch the wooden stick to pierce and pop it, or right-click to dismiss."
            : "Click to lock and view details. Drag to move across desktop. Double-click to open in Memo. Right-click for actions.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - SwiftUI Bubble Preview Face (Used in BubbleSettingsView & EntryEditor)

struct BubbleFaceView: View {
    let state: BubbleRenderState

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var diameter: CGFloat { state.diameter }

    private var causticShadowColor: Color {
        if BubbleColor.isClear(state.colorHex) {
            return Color.white.opacity(state.isDragging ? 0.18 : 0.11)
        }
        let norm = BubbleMetrics.normalizedOpacity(state.opacity)
        return BubbleColor.color(state.colorHex).opacity((state.isDragging ? 0.26 : 0.17) + norm * 0.10)
    }

    var body: some View {
        let typography = BubbleTypographyStack(
            entry: state.entry,
            diameter: diameter,
            displayFields: state.displayFields
        )
        ZStack {
            BubbleOpticalLayers(
                diameter: diameter,
                colorHex: state.colorHex,
                opacity: state.opacity,
                adheredEdge: state.adheredEdge,
                squish: reduceMotion ? 0 : state.squish,
                isHovered: state.isHovered,
                isDragging: state.isDragging,
                isSelected: state.isSelected,
                reduceTransparency: reduceTransparency
            )
            typography
            if state.isPendingPop {
                CompletedStabDotView(diameter: diameter)
                    .offset(x: diameter * 0.27, y: -diameter * 0.27)
            }
        }
        .frame(width: diameter, height: diameter)
        .shadow(
            color: causticShadowColor,
            radius: state.isDragging ? 10 : 6,
            x: diameter * 0.04,
            y: diameter * 0.06
        )
        .shadow(
            color: .black.opacity(state.isDragging ? 0.24 : 0.14),
            radius: state.isDragging ? 14 : 9,
            x: 0,
            y: state.isDragging ? 5.5 : 3.2
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(typography.accessibilitySummary)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Exterior Diffused Sphere Shadow & Caustic Glow View

/// Draws a two-tier ambient drop shadow and subtle transmitted caustic floor glow strictly
/// OUTSIDE the circular glass silhouette (using an even-odd punch-out clip) so the
/// crystal-clear interior is never darkened or clouded.
private final class BubbleSphereShadowView: NSView {
    var diameter: CGFloat {
        didSet {
            if abs(oldValue - diameter) > 0.1 { needsDisplay = true }
        }
    }
    var colorHex: String {
        didSet {
            if oldValue != colorHex { needsDisplay = true }
        }
    }
    var opacity: Double {
        didSet {
            if abs(oldValue - opacity) > 0.005 { needsDisplay = true }
        }
    }
    var isDragging: Bool = false {
        didSet {
            if oldValue != isDragging { needsDisplay = true }
        }
    }
    var clipPlanes: [BubbleClipPlane] = [] {
        didSet {
            if oldValue != clipPlanes { needsDisplay = true }
        }
    }

    init(frame: NSRect, diameter: CGFloat, colorHex: String, opacity: Double) {
        self.diameter = diameter
        self.colorHex = colorHex
        self.opacity = opacity
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let inset = BubbleMetrics.canvasInset
        let radius = diameter * 0.5
        let center = CGPoint(x: inset + radius, y: inset + radius)
        let contourPath = BubbleCohesionGeometry.makeBubbleContourPath(
            radius: radius,
            clipPlanes: clipPlanes,
            center: center
        )

        // Punch out the interior so the shadow and caustic glow only exist outside the glass sphere.
        let outsideClip = CGMutablePath()
        outsideClip.addRect(bounds)
        outsideClip.addPath(contourPath)

        cg.saveGState()
        cg.addPath(outsideClip)
        cg.clip(using: .evenOdd)

        // 1. Soft wide elevation shadow
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: isDragging ? -7.5 : -3.5),
            blur: isDragging ? 20.0 : 12.0,
            color: NSColor.black.withAlphaComponent(isDragging ? 0.24 : 0.14).cgColor
        )
        cg.setFillColor(NSColor.black.cgColor)
        cg.addPath(contourPath)
        cg.fillPath()
        cg.restoreGState()

        // 2. Tight contact occlusion shadow
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: isDragging ? -2.0 : -1.2),
            blur: 3.5,
            color: NSColor.black.withAlphaComponent(isDragging ? 0.08 : 0.10).cgColor
        )
        cg.setFillColor(NSColor.black.cgColor)
        cg.addPath(contourPath)
        cg.fillPath()
        cg.restoreGState()

        // 3. Subtle transmitted caustic floor glow toward lower-right (~4:45)
        let isClear = BubbleColor.isClear(colorHex)
        let normOp = BubbleMetrics.normalizedOpacity(opacity)
        let causticColor: NSColor
        if isClear {
            causticColor = NSColor(srgbRed: 0.88, green: 0.95, blue: 1.0, alpha: isDragging ? 0.13 : 0.09)
        } else {
            let base = BubbleColor.nsColor(colorHex)
            let lifted = base.blended(withFraction: 0.32, of: .white) ?? base
            let alpha = (isDragging ? 0.24 : 0.16) + normOp * 0.08
            causticColor = lifted.withAlphaComponent(alpha)
        }
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: diameter * 0.055, height: -diameter * 0.085),
            blur: isDragging ? 14.0 : 9.0,
            color: causticColor.cgColor
        )
        cg.setFillColor(NSColor.black.cgColor)
        cg.addPath(contourPath)
        cg.fillPath()
        cg.restoreGState()

        cg.restoreGState()
    }
}

// MARK: - Single-Window In-Stage Bubble Item View (Crystal Glass + 120 Hz GPU Layer)

/// Renders one crystal-clear Liquid Glass bubble inside the single desktop stage window
/// with zero z-order obstruction and zero SwiftUI teardown during 120 Hz motion.
final class BubbleItemView: NSView {
    let entryID: String
    private(set) var circleDiameter: CGFloat

    private let viewModel: BubbleViewModel
    private let hostingView: NSHostingView<BubbleGlassContentView>
    private let bubbleClipContainer: NSView
    private let clipMaskLayer = CAShapeLayer()
    private let contourDarkRimLayer = CAShapeLayer()
    private let contourRimLayer = CAShapeLayer()
    private let dynamicSpecularLayer = CALayer()
    private let edgeContactGlowLayer = CAShapeLayer()
    private let stageView: NSView
    private let shadowView: BubbleSphereShadowView

    private var lastAppliedScale: CGFloat = 1.0
    private var lastStretchVector: CGVector = .zero
    private var lastLightShift: CGVector = .zero
    private var lastAppliedTransform: CATransform3D = CATransform3DIdentity
    private var lastClipPlanes: [BubbleClipPlane] = []
    private var isCurrentlyDragging = false
    private var isCurrentlyHovered = false
    private var reduceMotionEnabled: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var accessibilityObserver: NSObjectProtocol?

    private static let specularHighlightImage: CGImage? = makeSpecularHighlightImage()

    var currentVisualScale: CGFloat { lastAppliedScale }

    init(state: BubbleRenderState, entryID: String) {
        self.entryID = entryID
        self.circleDiameter = state.diameter

        let contentState = BubbleContentState(from: state)
        let vm = BubbleViewModel(content: contentState)
        self.viewModel = vm
        self.hostingView = NSHostingView(rootView: BubbleGlassContentView(viewModel: vm))

        let panelSize = BubbleMetrics.panelDimension(for: state.diameter)
        let panelBounds = NSRect(x: 0, y: 0, width: panelSize, height: panelSize)
        self.stageView = NSView(frame: panelBounds)
        self.shadowView = BubbleSphereShadowView(
            frame: panelBounds,
            diameter: state.diameter,
            colorHex: state.colorHex,
            opacity: state.opacity
        )

        let inset = BubbleMetrics.canvasInset
        let containerRect = NSRect(x: inset, y: inset, width: state.diameter, height: state.diameter)
        self.bubbleClipContainer = NSView(frame: containerRect)

        super.init(frame: panelBounds)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        stageView.wantsLayer = true
        stageView.layer?.backgroundColor = NSColor.clear.cgColor
        stageView.autoresizingMask = [.width, .height]
        addSubview(stageView)

        shadowView.autoresizingMask = [.width, .height]
        stageView.addSubview(shadowView)

        // Unflipped AppKit container so CAShapeLayer mask coordinates stay +y up.
        bubbleClipContainer.wantsLayer = true
        bubbleClipContainer.layer?.backgroundColor = NSColor.clear.cgColor
        stageView.addSubview(bubbleClipContainer)

        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.frame = NSRect(origin: .zero, size: containerRect.size)
        bubbleClipContainer.addSubview(hostingView)

        let noAnim: [String: CAAction] = [
            "position": NSNull(),
            "bounds": NSNull(),
            "opacity": NSNull(),
            "path": NSNull(),
            "transform": NSNull(),
            "hidden": NSNull()
        ]

        dynamicSpecularLayer.contents = Self.specularHighlightImage
        dynamicSpecularLayer.contentsGravity = .resizeAspect
        dynamicSpecularLayer.opacity = 0
        dynamicSpecularLayer.actions = noAnim
        bubbleClipContainer.layer?.addSublayer(dynamicSpecularLayer)

        edgeContactGlowLayer.fillColor = nil
        edgeContactGlowLayer.strokeColor = NSColor.white.withAlphaComponent(0.65).cgColor
        edgeContactGlowLayer.lineWidth = 2.0
        edgeContactGlowLayer.lineCap = .round
        edgeContactGlowLayer.opacity = 0
        edgeContactGlowLayer.isHidden = true
        edgeContactGlowLayer.actions = noAnim
        bubbleClipContainer.layer?.addSublayer(edgeContactGlowLayer)

        layoutInternalOpticalLayers(diameter: state.diameter)

        clipMaskLayer.fillColor = NSColor.white.cgColor

        contourDarkRimLayer.fillColor = nil
        contourDarkRimLayer.strokeColor = NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.10).cgColor
        contourDarkRimLayer.lineWidth = 0.85
        contourDarkRimLayer.lineJoin = .round
        contourDarkRimLayer.lineCap = .round
        contourDarkRimLayer.isHidden = true
        contourDarkRimLayer.frame = containerRect
        contourDarkRimLayer.actions = noAnim
        stageView.layer?.addSublayer(contourDarkRimLayer)

        contourRimLayer.fillColor = nil
        contourRimLayer.strokeColor = NSColor.white.withAlphaComponent(0.28).cgColor
        contourRimLayer.lineWidth = 0.70
        contourRimLayer.lineJoin = .round
        contourRimLayer.lineCap = .round
        contourRimLayer.isHidden = true
        contourRimLayer.frame = containerRect
        contourRimLayer.actions = noAnim
        stageView.layer?.addSublayer(contourRimLayer)

        updateRasterizationScale()

        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
    }

    deinit {
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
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

    private func updateRasterizationScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        hostingView.layer?.shouldRasterize = true
        hostingView.layer?.rasterizationScale = scale
        shadowView.layer?.shouldRasterize = true
        shadowView.layer?.rasterizationScale = scale
    }

    /// Mouse routing is handled centrally by `BubbleStageView` in exact Z-order.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var circleFrame: NSRect {
        let inset = BubbleMetrics.canvasInset
        return NSRect(x: inset, y: inset, width: circleDiameter, height: circleDiameter)
    }

    func isPointInsideCircle(_ localPoint: NSPoint) -> Bool {
        let dx = localPoint.x - bounds.midX
        let dy = localPoint.y - bounds.midY
        let r = circleDiameter * 0.5
        return (dx * dx + dy * dy) <= (r * r)
    }

    // MARK: Content State & 120 Hz GPU Physics Deformation

    func applyContent(state: BubbleRenderState) {
        let diameterChanged = abs(circleDiameter - state.diameter) > 0.1
        circleDiameter = state.diameter
        shadowView.diameter = state.diameter
        shadowView.colorHex = state.colorHex
        shadowView.opacity = state.opacity

        if isCurrentlyDragging != state.isDragging || isCurrentlyHovered != state.isHovered {
            isCurrentlyDragging = state.isDragging
            isCurrentlyHovered = state.isHovered
            shadowView.isDragging = state.isDragging
        }

        if diameterChanged {
            let rect = circleFrame
            bubbleClipContainer.frame = rect
            hostingView.frame = NSRect(origin: .zero, size: rect.size)
            contourDarkRimLayer.frame = rect
            contourRimLayer.frame = rect
            layoutInternalOpticalLayers(diameter: state.diameter)
            if !lastClipPlanes.isEmpty {
                let r = circleDiameter * 0.5
                let contourPath = BubbleCohesionGeometry.makeBubbleContourPath(
                    radius: r,
                    clipPlanes: lastClipPlanes,
                    center: CGPoint(x: r, y: r)
                )
                clipMaskLayer.frame = CGRect(x: 0, y: 0, width: circleDiameter, height: circleDiameter)
                clipMaskLayer.path = contourPath
                contourDarkRimLayer.path = contourPath
                contourRimLayer.path = contourPath
            }
        }

        let nextContent = BubbleContentState(from: state)
        if viewModel.content != nextContent {
            viewModel.content = nextContent
        }
    }

    func applyCohesionContour(clipPlanes: [BubbleClipPlane]) {
        guard clipPlanes != lastClipPlanes else { return }
        lastClipPlanes = clipPlanes

        if Self.clipPlanesMeaningfullyChanged(shadowView.clipPlanes, clipPlanes) {
            shadowView.clipPlanes = clipPlanes
        }

        if clipPlanes.isEmpty {
            bubbleClipContainer.layer?.mask = nil
            contourDarkRimLayer.isHidden = true
            contourDarkRimLayer.path = nil
            contourRimLayer.isHidden = true
            contourRimLayer.path = nil
        } else {
            let r = circleDiameter * 0.5
            let contourPath = BubbleCohesionGeometry.makeBubbleContourPath(
                radius: r,
                clipPlanes: clipPlanes,
                center: CGPoint(x: r, y: r)
            )
            clipMaskLayer.frame = CGRect(x: 0, y: 0, width: circleDiameter, height: circleDiameter)
            clipMaskLayer.path = contourPath
            bubbleClipContainer.layer?.mask = clipMaskLayer
            contourDarkRimLayer.frame = circleFrame
            contourDarkRimLayer.path = contourPath
            contourDarkRimLayer.isHidden = false
            contourRimLayer.frame = circleFrame
            contourRimLayer.path = contourPath
            contourRimLayer.isHidden = false
        }
    }

    private static func clipPlanesMeaningfullyChanged(_ a: [BubbleClipPlane], _ b: [BubbleClipPlane]) -> Bool {
        guard a.count == b.count else { return true }
        for (pa, pb) in zip(a, b) {
            if abs(pa.distance - pb.distance) > 0.35
                || abs(pa.normal.dx - pb.normal.dx) > 0.02
                || abs(pa.normal.dy - pb.normal.dy) > 0.02 {
                return true
            }
        }
        return false
    }

    @discardableResult
    func stepVisualScale(isDragging: Bool, isHovered: Bool, dt: CGFloat) -> CGFloat {
        if reduceMotionEnabled {
            lastAppliedScale = 1.0
            return 1.0
        }
        let targetLift: CGFloat = isDragging ? 1.042 : (isHovered ? 1.020 : 1.0)
        let clampedDt = min(max(dt, 0), 1.0 / 20.0)
        let liftBlend = 1.0 - exp(-22.0 * clampedDt)
        lastAppliedScale += (targetLift - lastAppliedScale) * liftBlend
        if abs(targetLift - lastAppliedScale) < 0.0005 {
            lastAppliedScale = targetLift
        }
        return lastAppliedScale
    }

    /// Applies 120 Hz GPU `CATransform3D` deformation: subtle hover/drag lift,
    /// organic meniscus elongation, crisp bounce wobble (~120 ms rebound),
    /// dynamic specular parallax, and live wall-contact meniscus glow.
    func applyPhysicsDeformation(
        adheredEdge: BubbleEdge?,
        squish: CGFloat,
        impactSquish: CGFloat,
        impactAngle: CGFloat,
        impactNormal: CGVector = .zero,
        isDragging: Bool,
        isHovered: Bool,
        meniscusStretch: CGVector = .zero,
        lightShift: CGVector = .zero,
        stepScale: Bool = true,
        dt: CGFloat = 1.0 / 60.0
    ) {
        guard let stageLayer = stageView.layer else { return }
        if reduceMotionEnabled {
            lastAppliedScale = 1.0
            lastStretchVector = .zero
            lastLightShift = .zero
            dynamicSpecularLayer.opacity = 0
            edgeContactGlowLayer.isHidden = true
            if !CATransform3DEqualToTransform(lastAppliedTransform, CATransform3DIdentity) {
                lastAppliedTransform = CATransform3DIdentity
                stageLayer.transform = CATransform3DIdentity
            }
            return
        }

        let clampedDt = min(max(dt, 0), 1.0 / 20.0)
        if stepScale {
            _ = stepVisualScale(isDragging: isDragging, isHovered: isHovered, dt: clampedDt)
        }

        let stretchBlend = 1.0 - exp(-20.0 * clampedDt)
        lastStretchVector.dx += (meniscusStretch.dx - lastStretchVector.dx) * stretchBlend
        lastStretchVector.dy += (meniscusStretch.dy - lastStretchVector.dy) * stretchBlend
        let stretchMag = hypot(lastStretchVector.dx, lastStretchVector.dy)
        if stretchMag < 0.001 && hypot(meniscusStretch.dx, meniscusStretch.dy) < 0.001 {
            lastStretchVector = .zero
        }

        let shiftBlend = 1.0 - exp(-16.0 * clampedDt)
        let clampedTargetShift = CGVector(
            dx: min(max(lightShift.dx, -1.0), 1.0),
            dy: min(max(lightShift.dy, -1.0), 1.0)
        )
        lastLightShift.dx += (clampedTargetShift.dx - lastLightShift.dx) * shiftBlend
        lastLightShift.dy += (clampedTargetShift.dy - lastLightShift.dy) * shiftBlend
        let lightShiftMag = hypot(lastLightShift.dx, lastLightShift.dy)
        if lightShiftMag < 0.002 && hypot(clampedTargetShift.dx, clampedTargetShift.dy) < 0.002 {
            lastLightShift = .zero
        }

        updateDynamicSpecularLayer(isDragging: isDragging, isHovered: isHovered, shift: lastLightShift)
        updateEdgeContactGlowLayer(adheredEdge: adheredEdge, squish: squish)

        let imp = min(max(impactSquish, -0.45), 1.0)
        if abs(lastAppliedScale - 1.0) < 0.0005
            && abs(imp) <= 0.005
            && stretchMag <= 0.001
            && !isDragging
            && !isHovered {
            if !CATransform3DEqualToTransform(lastAppliedTransform, CATransform3DIdentity) {
                lastAppliedTransform = CATransform3DIdentity
                stageLayer.transform = CATransform3DIdentity
            }
            return
        }

        let panelSize = bounds.width
        let ap = stageLayer.anchorPoint
        let originOffset = CGPoint(x: ap.x * stageView.bounds.width, y: ap.y * stageView.bounds.height)
        let centerAnchor = CGPoint(x: panelSize * 0.5 - originOffset.x, y: panelSize * 0.5 - originOffset.y)

        var transform = CATransform3DIdentity

        transform = CATransform3DTranslate(transform, centerAnchor.x, centerAnchor.y, 0)
        transform = CATransform3DScale(transform, lastAppliedScale, lastAppliedScale, 1.0)
        transform = CATransform3DTranslate(transform, -centerAnchor.x, -centerAnchor.y, 0)

        // Subtle liquid meniscus elongation toward stretched bridge
        if stretchMag > 0.001 {
            let sMag = min(stretchMag, 0.05)
            let sAngle = atan2(lastStretchVector.dy, lastStretchVector.dx)
            transform = CATransform3DTranslate(transform, centerAnchor.x, centerAnchor.y, 0)
            transform = CATransform3DRotate(transform, sAngle, 0, 0, 1)
            transform = CATransform3DScale(transform, 1.0 + sMag, 1.0 - sMag * 0.55, 1.0)
            transform = CATransform3DRotate(transform, -sAngle, 0, 0, 1)
            transform = CATransform3DTranslate(transform, -centerAnchor.x, -centerAnchor.y, 0)
        }

        // Basketball-bounce area-conserving compression & contact-side anchoring
        if abs(imp) > 0.005 {
            let impCompress = max(0.84, min(1.08, 1.0 - 0.145 * imp))
            let impBulge = pow(impCompress, -0.78)
            if imp > 0 {
                let nMag = hypot(impactNormal.dx, impactNormal.dy)
                if nMag > 0.01 {
                    let shiftMag = circleDiameter * 0.5 * (1.0 - impCompress) * 0.55
                    transform = CATransform3DTranslate(
                        transform,
                        (impactNormal.dx / nMag) * shiftMag,
                        (impactNormal.dy / nMag) * shiftMag,
                        0
                    )
                }
            }
            transform = CATransform3DTranslate(transform, centerAnchor.x, centerAnchor.y, 0)
            transform = CATransform3DRotate(transform, impactAngle, 0, 0, 1)
            transform = CATransform3DScale(transform, impCompress, impBulge, 1.0)
            transform = CATransform3DRotate(transform, -impactAngle, 0, 0, 1)
            transform = CATransform3DTranslate(transform, -centerAnchor.x, -centerAnchor.y, 0)
        }

        if !CATransform3DEqualToTransform(lastAppliedTransform, transform) {
            lastAppliedTransform = transform
            stageLayer.transform = transform
        }
    }

    private func layoutInternalOpticalLayers(diameter: CGFloat) {
        let glintSize = max(24.0, diameter * 0.36)
        dynamicSpecularLayer.bounds = CGRect(x: 0, y: 0, width: glintSize, height: glintSize)
        dynamicSpecularLayer.position = CGPoint(x: diameter * 0.34, y: diameter * 0.68)
        edgeContactGlowLayer.frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
    }

    private func updateDynamicSpecularLayer(isDragging: Bool, isHovered: Bool, shift: CGVector) {
        let maxShift = min(5.0, circleDiameter * 0.045)
        dynamicSpecularLayer.position = CGPoint(
            x: circleDiameter * 0.34 + shift.dx * maxShift,
            y: circleDiameter * 0.68 + shift.dy * maxShift
        )
        let motionBoost = Float(min(1.0, hypot(shift.dx, shift.dy))) * 0.14
        let targetOpacity: Float = isDragging ? 0.24 : (isHovered ? 0.17 : motionBoost)
        dynamicSpecularLayer.opacity = targetOpacity
    }

    private func updateEdgeContactGlowLayer(adheredEdge: BubbleEdge?, squish: CGFloat) {
        guard lastClipPlanes.isEmpty, let edge = adheredEdge, squish > 0.08 else {
            if !edgeContactGlowLayer.isHidden {
                edgeContactGlowLayer.isHidden = true
                edgeContactGlowLayer.opacity = 0
            }
            return
        }
        // Unflipped AppKit coordinates (+y up): 0=right, +pi/2=top, pi=left, -pi/2=bottom
        let centerAngle: CGFloat = switch edge {
        case .right: 0
        case .top: .pi * 0.5
        case .left: .pi
        case .bottom: -.pi * 0.5
        }
        let r = max(1.0, circleDiameter * 0.5 - 1.5)
        let center = CGPoint(x: circleDiameter * 0.5, y: circleDiameter * 0.5)
        let arcSpan: CGFloat = 0.28
        let arcPath = CGMutablePath()
        arcPath.addArc(
            center: center,
            radius: r,
            startAngle: centerAngle - arcSpan,
            endAngle: centerAngle + arcSpan,
            clockwise: false
        )
        edgeContactGlowLayer.path = arcPath
        edgeContactGlowLayer.opacity = Float(min(max(squish, 0), 1)) * 0.62
        edgeContactGlowLayer.isHidden = false
    }

    private static func makeSpecularHighlightImage() -> CGImage? {
        let size = 64
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let invHalf = 2.0 / Float(size)
        for py in 0..<size {
            let y = 1.0 - (Float(py) + 0.5) * invHalf
            for px in 0..<size {
                let x = (Float(px) + 0.5) * invHalf - 1.0
                let dSq = x * x + y * y
                if dSq >= 1.0 { continue }
                let falloff = exp(-dSq * 4.2) * (1.0 - dSq)
                let a = UInt8(min(max(falloff * 255.0, 0), 255))
                let idx = (py * size + px) * 4
                bytes[idx] = a
                bytes[idx + 1] = a
                bytes[idx + 2] = a
                bytes[idx + 3] = a
            }
        }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
