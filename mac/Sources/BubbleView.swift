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
    var isDragging: Bool = false
    var isHovered: Bool = false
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

    init(from render: BubbleRenderState) {
        self.entry = render.entry
        self.colorHex = render.colorHex
        self.opacity = render.opacity
        self.diameter = render.diameter
        self.isDragging = render.isDragging
        self.isHovered = render.isHovered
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

/// Pure optical glass sphere: ultra-transparent interior showing sharp desktop content
/// underneath, paired with 3D lens thickness bevels, top-right specular rim arc,
/// bottom caustic bounce crescent, and micro chromatic dispersion.
struct BubbleOpticalLayers: View {
    let diameter: CGFloat
    let colorHex: String
    let opacity: Double
    let adheredEdge: BubbleEdge?
    let squish: CGFloat
    let isHovered: Bool
    let isDragging: Bool
    let reduceTransparency: Bool

    private var isClearGlass: Bool { BubbleColor.isClear(colorHex) }
    private var tint: Color { BubbleColor.color(colorHex) }
    private var normOpacity: Double { BubbleMetrics.normalizedOpacity(opacity) }

    var body: some View {
        ZStack {
            crystalGlassBody
            innerLensThicknessBevel
            causticAndSpecularArcs
            chromaticDispersionRim
            precisionBevelRim
            if let edge = adheredEdge, squish > 0.10 {
                meniscusContactGlow(for: edge, intensity: squish)
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }

    /// Ultra-transparent Fresnel liquid-film surface: keeps the center crystal clear
    /// while concentrating luminous soap-film curvature and iridescent sheen toward the perimeter.
    @ViewBuilder
    private var crystalGlassBody: some View {
        if reduceTransparency {
            Circle()
                .fill(
                    LinearGradient(
                        colors: isClearGlass
                            ? [Color(red: 0.22, green: 0.25, blue: 0.30), Color(red: 0.14, green: 0.17, blue: 0.22)]
                            : [tint.opacity(0.88), tint.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        } else if isClearGlass {
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: .white.opacity(0.01 + normOpacity * 0.12), location: 0.00),
                        .init(color: Color(red: 0.86, green: 0.94, blue: 1.0).opacity(0.03 + normOpacity * 0.18), location: 0.62),
                        .init(color: Color(red: 0.78, green: 0.90, blue: 1.0).opacity(0.10 + normOpacity * 0.26), location: 0.84),
                        .init(color: .white.opacity(0.20 + normOpacity * 0.34), location: 0.96),
                        .init(color: .white.opacity(0.32 + normOpacity * 0.36), location: 0.995),
                        .init(color: .clear, location: 1.00)
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter * 0.50
                )
                // Soft soap-film pearl/ice iridescence confined strictly to the outer 20% shell
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            stops: [
                                .init(color: Color(red: 0.72, green: 0.88, blue: 1.0).opacity(0.16), location: 0.00),
                                .init(color: Color(red: 0.95, green: 0.90, blue: 1.0).opacity(0.14), location: 0.25),
                                .init(color: Color(red: 0.72, green: 0.96, blue: 0.98).opacity(0.18), location: 0.50),
                                .init(color: Color(red: 1.0, green: 0.95, blue: 0.88).opacity(0.15), location: 0.75),
                                .init(color: Color(red: 0.72, green: 0.88, blue: 1.0).opacity(0.16), location: 1.00)
                            ],
                            center: .center
                        ),
                        lineWidth: max(4.0, diameter * 0.085)
                    )
                    .blur(radius: max(2.2, diameter * 0.032))
            }
            .clipShape(Circle())
        } else {
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: tint.opacity(0.02 + normOpacity * 0.16), location: 0.00),
                        .init(color: tint.opacity(0.06 + normOpacity * 0.24), location: 0.64),
                        .init(color: tint.opacity(0.14 + normOpacity * 0.34), location: 0.86),
                        .init(color: tint.opacity(0.24 + normOpacity * 0.42), location: 0.97),
                        .init(color: .white.opacity(0.28), location: 0.995),
                        .init(color: .clear, location: 1.00)
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter * 0.50
                )
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.22),
                                tint.opacity(0.24),
                                Color(red: 0.82, green: 0.94, blue: 1.0).opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: max(3.5, diameter * 0.075)
                    )
                    .blur(radius: max(2.0, diameter * 0.028))
            }
            .clipShape(Circle())
        }
    }

    /// Subtle 3D spherical inner-refraction depth band right inside the perimeter (never clouds the center).
    private var innerLensThicknessBevel: some View {
        ZStack {
            Circle()
                .inset(by: 3.2)
                .stroke(
                    LinearGradient(
                        colors: [
                            .black.opacity(0.09),
                            .clear,
                            .black.opacity(0.11)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.4
                )
                .blur(radius: 1.6)
                .clipShape(Circle())

            Circle()
                .inset(by: 2.0)
                .stroke(
                    AngularGradient(
                        stops: [
                            .init(color: .clear, location: 0.00),
                            .init(color: .white.opacity(0.18), location: 0.14),
                            .init(color: .white.opacity(0.32), location: 0.25),
                            .init(color: .white.opacity(0.14), location: 0.36),
                            .init(color: .clear, location: 0.48),
                            .init(color: .black.opacity(0.09), location: 0.62),
                            .init(color: .white.opacity(0.24), location: 0.83),
                            .init(color: .clear, location: 0.95),
                            .init(color: .clear, location: 1.00)
                        ],
                        center: .center
                    ),
                    lineWidth: 2.6
                )
                .blur(radius: 1.0)
                .clipShape(Circle())
        }
    }

    private var causticAndSpecularArcs: some View {
        ZStack {
            // Subtle narrow inward bottom caustic bounce glow
            Circle()
                .trim(from: 0.14, to: 0.36)
                .stroke(
                    LinearGradient(
                        colors: [.clear, .white.opacity(reduceTransparency ? 0.28 : 0.62), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 3.2, lineCap: .round)
                )
                .padding(1.6)
                .blur(radius: 2.0)
                .clipShape(Circle())

            // Crisp bottom caustic rim highlight
            Circle()
                .trim(from: 0.15, to: 0.35)
                .stroke(
                    LinearGradient(
                        colors: [.clear, .white.opacity(reduceTransparency ? 0.45 : 0.94), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
                )
                .padding(0.65)

            // Lower-right warm-pearl bounce caustic crescent
            Circle()
                .trim(from: 0.08, to: 0.26)
                .stroke(
                    LinearGradient(
                        colors: [
                            .clear,
                            Color(red: 1.0, green: 0.97, blue: 0.91).opacity(reduceTransparency ? 0.16 : 0.34),
                            .clear
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    ),
                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                )
                .padding(2.4)
                .blur(radius: 2.2)
                .clipShape(Circle())

            // Upper-left delicate glass dome glint
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(reduceTransparency ? 0.18 : 0.34), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: diameter * 0.42, height: diameter * 0.16)
                .rotationEffect(.degrees(-26))
                .offset(x: -diameter * 0.10, y: -diameter * 0.27)
                .blur(radius: 1.5)
                .clipShape(Circle())

            // Whisper-thin top-right specular sheen
            Circle()
                .trim(from: 0.74, to: 0.95)
                .stroke(
                    LinearGradient(
                        colors: [.clear, .white.opacity(reduceTransparency ? 0.26 : 0.50), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
                .padding(1.0)
                .blur(radius: 1.2)
                .clipShape(Circle())

            // Crisp top-right specular rim line
            Circle()
                .trim(from: 0.74, to: 0.95)
                .stroke(
                    LinearGradient(
                        colors: [.clear, .white.opacity(reduceTransparency ? 0.45 : 0.92), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
                )
                .padding(0.6)
        }
    }

    private var chromaticDispersionRim: some View {
        ZStack {
            Circle()
                .trim(from: 0.42, to: 0.62)
                .stroke(
                    LinearGradient(
                        colors: [
                            .clear,
                            Color(red: 0.66, green: 0.78, blue: 1.0).opacity(reduceTransparency ? 0.14 : 0.34),
                            .clear
                        ],
                        startPoint: .bottom,
                        endPoint: .top
                    ),
                    style: StrokeStyle(lineWidth: 0.8, lineCap: .round)
                )
                .padding(0.55)

            Circle()
                .trim(from: 0.04, to: 0.20)
                .stroke(
                    LinearGradient(
                        colors: [
                            .clear,
                            Color(red: 1.0, green: 0.96, blue: 0.88).opacity(reduceTransparency ? 0.14 : 0.28),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    style: StrokeStyle(lineWidth: 0.8, lineCap: .round)
                )
                .padding(0.55)
        }
    }

    private var precisionBevelRim: some View {
        let boost = (isHovered || isDragging) ? 0.16 : 0.0
        let rimTint = isClearGlass ? Color(red: 0.85, green: 0.94, blue: 1.0) : tint
        return Circle()
            .strokeBorder(
                AngularGradient(
                    stops: [
                        .init(color: .white.opacity(0.24 + boost), location: 0.00),
                        .init(color: rimTint.opacity(0.36 + boost), location: 0.14),
                        .init(color: .white.opacity(0.92 + boost * 0.5), location: 0.25),
                        .init(color: Color(red: 0.86, green: 0.95, blue: 1.0).opacity(0.32 + boost), location: 0.36),
                        .init(color: Color(red: 0.70, green: 0.84, blue: 1.0).opacity(0.34 + boost), location: 0.50),
                        .init(color: .white.opacity(0.22 + boost), location: 0.66),
                        .init(color: .white.opacity(0.94 + boost * 0.5), location: 0.83),
                        .init(color: rimTint.opacity(0.44 + boost), location: 0.94),
                        .init(color: .white.opacity(0.24 + boost), location: 1.00)
                    ],
                    center: .center
                ),
                lineWidth: (isHovered || isDragging) ? 1.15 : 0.90
            )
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
                .white.opacity(0.54 * Double(intensity)),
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

    private var isHighPriority: Bool { entry.effectivePriority == .high }

    private var eyebrowText: String? {
        guard diameter >= 80 else { return nil }
        let trimmedSubject = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSubject.isEmpty {
            return trimmedSubject
        }
        if entry.kind == .exam { return "Exam" }
        let type = entry.typeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return type.isEmpty ? nil : type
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

    var body: some View {
        VStack(spacing: max(2.5, diameter * 0.034)) {
            if eyebrowText != nil || isHighPriority {
                HStack(spacing: 4) {
                    if isHighPriority {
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
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(1)
                            .shadow(color: .black.opacity(0.42), radius: 1.8, x: 0, y: 0.6)
                    }
                }
            }

            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                .font(.system(size: max(10.5, diameter * 0.128), weight: .semibold, design: .default))
                .multilineTextAlignment(.center)
                .lineLimit(diameter < 96 ? 2 : 3)
                .minimumScaleFactor(0.74)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 2.2, x: 0, y: 0.8)
                .shadow(color: .black.opacity(0.20), radius: 5.0, x: 0, y: 1.5)

            if let badge = dueBadge, diameter >= 74 {
                Text(badge.text)
                    .font(.system(size: max(8.0, diameter * 0.088), weight: .medium, design: .default))
                    .foregroundStyle(.white)
                    .padding(.horizontal, max(6.5, diameter * 0.068))
                    .padding(.vertical, max(1.8, diameter * 0.018))
                    .background(badgeBackground(badge), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(.white.opacity(badge.isUrgent ? 0.36 : 0.24), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 1.5, x: 0, y: 0.5)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, diameter * 0.14)
        .padding(.vertical, diameter * 0.11)
        .frame(width: diameter, height: diameter)
    }

    private func badgeBackground(_ badge: DueBadge) -> Color {
        if badge.isOverdue {
            return Color(red: 0.90, green: 0.18, blue: 0.20).opacity(0.78)
        }
        if badge.isUrgent {
            return Color(red: 0.92, green: 0.48, blue: 0.04).opacity(0.72)
        }
        return Color.black.opacity(0.22)
    }

    var accessibilitySummary: String {
        var items: [String] = ["\(entry.kind.title): \(entry.title)"]
        if !entry.subject.isEmpty { items.append(entry.subject) }
        if let badge = dueBadge { items.append(badge.text) }
        if isHighPriority { items.append("High priority") }
        return items.joined(separator: ", ")
    }
}

// MARK: - Persistent SwiftUI Content View

struct BubbleGlassContentView: View {
    @ObservedObject var viewModel: BubbleViewModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let content = viewModel.content
        let typography = BubbleTypographyStack(entry: content.entry, diameter: content.diameter)
        ZStack {
            BubbleOpticalLayers(
                diameter: content.diameter,
                colorHex: content.colorHex,
                opacity: content.opacity,
                adheredEdge: nil,
                squish: 0,
                isHovered: content.isHovered,
                isDragging: content.isDragging,
                reduceTransparency: reduceTransparency
            )
            typography
        }
        .frame(width: content.diameter, height: content.diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(typography.accessibilitySummary)
        .accessibilityHint("Drag to move across desktop. Double-click to open in Memo. Right-click for actions.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - SwiftUI Bubble Preview Face (Used in BubbleSettingsView & EntryEditor)

struct BubbleFaceView: View {
    let state: BubbleRenderState

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var diameter: CGFloat { state.diameter }

    var body: some View {
        let typography = BubbleTypographyStack(entry: state.entry, diameter: diameter)
        ZStack {
            BubbleOpticalLayers(
                diameter: diameter,
                colorHex: state.colorHex,
                opacity: state.opacity,
                adheredEdge: state.adheredEdge,
                squish: reduceMotion ? 0 : state.squish,
                isHovered: state.isHovered,
                isDragging: state.isDragging,
                reduceTransparency: reduceTransparency
            )
            typography
        }
        .frame(width: diameter, height: diameter)
        .shadow(
            color: .black.opacity(state.isDragging ? 0.22 : 0.14),
            radius: state.isDragging ? 13 : 8,
            x: 0,
            y: state.isDragging ? 5 : 3
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(typography.accessibilitySummary)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Exterior Diffused Sphere Shadow View

/// Draws a whisper-light ambient drop shadow strictly OUTSIDE the circular glass silhouette
/// (using an even-odd punch-out clip) so the crystal-clear interior is never darkened or clouded.
private final class BubbleSphereShadowView: NSView {
    var diameter: CGFloat {
        didSet {
            if abs(oldValue - diameter) > 0.1 { needsDisplay = true }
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

    init(frame: NSRect, diameter: CGFloat) {
        self.diameter = diameter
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

        // Punch out the interior so the shadow only exists outside the glass sphere.
        let outsideClip = CGMutablePath()
        outsideClip.addRect(bounds)
        outsideClip.addPath(contourPath)

        cg.saveGState()
        cg.addPath(outsideClip)
        cg.clip(using: .evenOdd)
        cg.setShadow(
            offset: CGSize(width: 0, height: isDragging ? -6.0 : -3.0),
            blur: isDragging ? 16.0 : 10.0,
            color: NSColor.black.withAlphaComponent(isDragging ? 0.22 : 0.12).cgColor
        )
        cg.setFillColor(NSColor.black.cgColor)
        cg.addPath(contourPath)
        cg.fillPath()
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
    private let stageView: NSView
    private let shadowView: BubbleSphereShadowView

    private var lastAppliedScale: CGFloat = 1.0
    private var lastAppliedTransform: CATransform3D = CATransform3DIdentity
    private var lastClipPlanes: [BubbleClipPlane] = []
    private var isCurrentlyDragging = false
    private var isCurrentlyHovered = false
    private var reduceMotionEnabled: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var accessibilityObserver: NSObjectProtocol?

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
        self.shadowView = BubbleSphereShadowView(frame: panelBounds, diameter: state.diameter)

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

        clipMaskLayer.fillColor = NSColor.white.cgColor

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

        if isCurrentlyDragging != state.isDragging || isCurrentlyHovered != state.isHovered {
            isCurrentlyDragging = state.isDragging
            isCurrentlyHovered = state.isHovered
            shadowView.isDragging = state.isDragging
        }

        if diameterChanged {
            let rect = circleFrame
            bubbleClipContainer.frame = rect
            hostingView.frame = NSRect(origin: .zero, size: rect.size)
            if !lastClipPlanes.isEmpty {
                let r = circleDiameter * 0.5
                clipMaskLayer.frame = CGRect(x: 0, y: 0, width: circleDiameter, height: circleDiameter)
                clipMaskLayer.path = BubbleCohesionGeometry.makeBubbleContourPath(
                    radius: r,
                    clipPlanes: lastClipPlanes,
                    center: CGPoint(x: r, y: r)
                )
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
        shadowView.clipPlanes = clipPlanes

        if clipPlanes.isEmpty {
            bubbleClipContainer.layer?.mask = nil
        } else {
            let r = circleDiameter * 0.5
            clipMaskLayer.frame = CGRect(x: 0, y: 0, width: circleDiameter, height: circleDiameter)
            clipMaskLayer.path = BubbleCohesionGeometry.makeBubbleContourPath(
                radius: r,
                clipPlanes: clipPlanes,
                center: CGPoint(x: r, y: r)
            )
            bubbleClipContainer.layer?.mask = clipMaskLayer
        }
    }

    /// Applies 120 Hz GPU `CATransform3D` deformation: subtle hover/drag lift
    /// and crisp bounce wobble (~120 ms rebound).
    func applyPhysicsDeformation(
        adheredEdge: BubbleEdge?,
        squish: CGFloat,
        impactSquish: CGFloat,
        impactAngle: CGFloat,
        isDragging: Bool,
        isHovered: Bool,
        dt: CGFloat = 1.0 / 60.0
    ) {
        guard let stageLayer = stageView.layer else { return }
        if reduceMotionEnabled {
            if !CATransform3DEqualToTransform(lastAppliedTransform, CATransform3DIdentity) {
                lastAppliedTransform = CATransform3DIdentity
                stageLayer.transform = CATransform3DIdentity
            }
            return
        }

        let targetLift: CGFloat = isDragging ? 1.042 : (isHovered ? 1.020 : 1.0)
        let clampedDt = min(max(dt, 0), 1.0 / 20.0)
        let liftBlend = 1.0 - exp(-22.0 * clampedDt)
        lastAppliedScale += (targetLift - lastAppliedScale) * liftBlend
        if abs(targetLift - lastAppliedScale) < 0.0005 {
            lastAppliedScale = targetLift
        }

        let imp = min(max(impactSquish, 0), 1)
        if abs(lastAppliedScale - 1.0) < 0.0005
            && imp <= 0.005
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

        // Brisk, springy collision/border impact wobble around sphere center
        if imp > 0.005 {
            let impCompress = 1.0 - 0.095 * imp
            let impBulge = 1.0 + 0.075 * imp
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
}
