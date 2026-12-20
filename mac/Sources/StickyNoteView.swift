import AppKit
import SwiftUI

// MARK: - Live Sticky Note View Model

@MainActor
final class StickyNoteViewModel: ObservableObject {
    @Published var entry: Entry
    @Published var settings: BubbleSettings
    @Published var noteState: StickyNoteState
    @Published var draftNotes: String
    @Published var isEditingNotes: Bool = false
    var isInteracting: Bool = false

    var onDragStart: ((CGPoint) -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var onDragEnd: ((CGPoint) -> Void)?
    var onBringToFront: (() -> Void)?
    var onResizeStart: ((StickyResizeEdge) -> Void)?
    var onResizeDelta: ((CGSize) -> Void)?
    var onResizeEnd: (() -> Void)?
    var onDoubleClickHeader: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    var onCommitNotes: ((String) -> Void)?
    var onToggleComplete: (() -> Void)?
    var onUnpin: (() -> Void)?
    var onEditInMemo: (() -> Void)?
    var onUpdateState: (((inout StickyNoteState) -> Void) -> Void)?
    var onResetState: (() -> Void)?
    var onMakePanelKey: (() -> Void)?

    /// Hook registered by `StickyEditableTextView.Coordinator` so pending edits flush on teardown.
    var flushTextHook: (() -> String?)?

    init(entry: Entry, settings: BubbleSettings, noteState: StickyNoteState) {
        self.entry = entry
        self.settings = settings
        self.noteState = noteState
        self.draftNotes = entry.notes
    }

    func flushDraftIfNeeded() -> String? {
        let latest = flushTextHook?() ?? draftNotes
        draftNotes = latest
        return latest
    }
}

// MARK: - Translucent Frosted Backdrop (AppKit NSVisualEffectView)

private final class MaskingVisualEffectView: NSVisualEffectView {
    var appliedRadiusKey: Int = -1
}

struct StickyVisualEffectView: NSViewRepresentable {
    let isLightBackground: Bool
    let cornerRadius: CGFloat

    private static var maskCache: [Int: NSImage] = [:]

    private static func roundedMaskImage(cornerRadius: CGFloat) -> (key: Int, image: NSImage) {
        let clamped = max(cornerRadius, 0)
        let key = Int((clamped * 2).rounded())
        if let cached = maskCache[key] {
            return (key, cached)
        }
        let r = CGFloat(key) * 0.5
        let dim = max(ceil(r) * 2.0 + 2.0, 4.0)
        let size = NSSize(width: dim, height: dim)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        if maskCache.count > 32 {
            maskCache.removeAll()
        }
        maskCache[key] = image
        return (key, image)
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = MaskingVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = .hudWindow
        view.appearance = NSAppearance(named: isLightBackground ? .aqua : .darkAqua)
        let mask = Self.roundedMaskImage(cornerRadius: cornerRadius)
        view.maskImage = mask.image
        view.appliedRadiusKey = mask.key
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != .hudWindow {
            nsView.material = .hudWindow
        }
        if nsView.state != .active {
            nsView.state = .active
        }
        let desiredAppearanceName: NSAppearance.Name = isLightBackground ? .aqua : .darkAqua
        if nsView.appearance?.name != desiredAppearanceName {
            nsView.appearance = NSAppearance(named: desiredAppearanceName)
        }
        if let masking = nsView as? MaskingVisualEffectView {
            let clamped = max(cornerRadius, 0)
            let desiredKey = Int((clamped * 2).rounded())
            if masking.appliedRadiusKey != desiredKey {
                let mask = Self.roundedMaskImage(cornerRadius: cornerRadius)
                masking.maskImage = mask.image
                masking.appliedRadiusKey = mask.key
            }
        }
    }
}

// MARK: - Inline Editable Sticky Text View (Transparent NSTextView)

struct StickyEditableTextView: NSViewRepresentable {
    @Binding var text: String
    let font: NSFont
    let textColor: NSColor
    let isEditing: Bool
    var isLocked: Bool = false
    var onEditingChanged: ((Bool) -> Void)?
    var onCommit: ((String) -> Void)?
    var onRequestKeyWindow: (() -> Void)?
    var onDragStart: ((CGPoint) -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var onDragEnd: ((CGPoint) -> Void)?
    var registerFlushHook: ((@escaping () -> String?) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = KeyRequestingStickyTextView()
        textView.delegate = context.coordinator
        textView.isLocked = isLocked
        textView.onRequestKeyWindow = onRequestKeyWindow
        textView.onDragStart = onDragStart
        textView.onDragMove = onDragMove
        textView.onDragEnd = onDragEnd
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 2, height: 4)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.font = font
        textView.textColor = textColor
        textView.insertionPointColor = textColor
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView

        let coordinator = context.coordinator
        registerFlushHook? { [weak coordinator] in
            coordinator?.textView?.string
        }

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? KeyRequestingStickyTextView else { return }
        textView.isLocked = isLocked
        textView.onRequestKeyWindow = onRequestKeyWindow
        textView.onDragStart = onDragStart
        textView.onDragMove = onDragMove
        textView.onDragEnd = onDragEnd

        if textView.font != font {
            textView.font = font
        }
        if textView.textColor != textColor {
            textView.textColor = textColor
            textView.insertionPointColor = textColor
        }

        let isFirstResponder = (textView.window?.firstResponder === textView)
        if !isFirstResponder && textView.string != text {
            context.coordinator.isProgrammaticUpdate = true
            textView.string = text
            context.coordinator.isProgrammaticUpdate = false
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: StickyEditableTextView
        weak var textView: NSTextView?
        var isProgrammaticUpdate = false

        init(_ parent: StickyEditableTextView) {
            self.parent = parent
        }

        func textDidBeginEditing(_ notification: Notification) {
            parent.onEditingChanged?(true)
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let tv = textView else { return }
            parent.text = tv.string
        }

        func textDidEndEditing(_ notification: Notification) {
            guard let tv = textView else { return }
            let final = tv.string
            parent.text = final
            parent.onEditingChanged?(false)
            parent.onCommit?(final)
        }
    }
}

private final class KeyRequestingStickyTextView: NSTextView {
    var isLocked = false
    var onRequestKeyWindow: (() -> Void)?
    var onDragStart: ((CGPoint) -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var onDragEnd: ((CGPoint) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        if isLocked
            || event.clickCount >= 2
            || event.modifierFlags.contains(.control)
            || event.modifierFlags.contains(.shift) {
            onRequestKeyWindow?()
            window?.makeFirstResponder(self)
            super.mouseDown(with: event)
            return
        }

        let isActivelyEditing = (window?.isKeyWindow == true && window?.firstResponder === self)
        let localPoint = convert(event.locationInWindow, from: nil)
        let isInEmptySpaceBelowText: Bool
        if string.isEmpty {
            isInEmptySpaceBelowText = true
        } else if let layoutManager, let textContainer {
            let usedRect = layoutManager.usedRect(for: textContainer)
            isInEmptySpaceBelowText = localPoint.y > usedRect.maxY + textContainerOrigin.y + 18.0
        } else {
            isInEmptySpaceBelowText = false
        }

        if isActivelyEditing && !isInEmptySpaceBelowText {
            super.mouseDown(with: event)
            return
        }

        guard let win = window else {
            super.mouseDown(with: event)
            return
        }

        let startScreenPoint = NSEvent.mouseLocation
        let threshold: CGFloat = 4.0
        var didStartDrag = false

        win.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] tracked, stop in
            guard let self, let tracked else {
                stop.pointee = true
                return
            }
            switch tracked.type {
            case .leftMouseDragged:
                let current = NSEvent.mouseLocation
                if !didStartDrag {
                    if hypot(current.x - startScreenPoint.x, current.y - startScreenPoint.y) >= threshold {
                        didStartDrag = true
                        self.onDragStart?(current)
                    }
                } else {
                    self.onDragMove?(current)
                }
            case .leftMouseUp:
                if didStartDrag {
                    self.onDragEnd?(NSEvent.mouseLocation)
                }
                stop.pointee = true
            default:
                break
            }
        }

        if !didStartDrag {
            onRequestKeyWindow?()
            win.makeFirstResponder(self)
            let rawIndex = characterIndexForInsertion(at: localPoint)
            let length = (string as NSString).length
            let clampedIdx = min(max(rawIndex, 0), length)
            setSelectedRange(NSRange(location: clampedIdx, length: 0))
        }
    }
}

// MARK: - AppKit Header Drag & Context Menu Interaction View

struct StickyDragInteractionView: NSViewRepresentable {
    let isLocked: Bool
    var showHandCursor: Bool = true
    var allowDoubleClick: Bool = true
    let onDragStart: (CGPoint) -> Void
    let onDragMove: (CGPoint) -> Void
    let onDragEnd: (CGPoint) -> Void
    let onBringToFront: () -> Void
    let onDoubleClick: () -> Void
    let onContextMenu: (NSEvent) -> Void

    func makeNSView(context: Context) -> StickyDragNSView {
        let view = StickyDragNSView()
        updateHandlers(on: view)
        return view
    }

    func updateNSView(_ nsView: StickyDragNSView, context: Context) {
        updateHandlers(on: nsView)
    }

    private func updateHandlers(on view: StickyDragNSView) {
        view.isLocked = isLocked
        view.showHandCursor = showHandCursor
        view.allowDoubleClick = allowDoubleClick
        view.onDragStart = onDragStart
        view.onDragMove = onDragMove
        view.onDragEnd = onDragEnd
        view.onBringToFront = onBringToFront
        view.onDoubleClick = onDoubleClick
        view.onContextMenu = onContextMenu
    }
}

final class StickyDragNSView: NSView {
    var isLocked = false {
        didSet {
            if oldValue != isLocked {
                window?.invalidateCursorRects(for: self)
            }
        }
    }
    var showHandCursor = true {
        didSet {
            if oldValue != showHandCursor {
                window?.invalidateCursorRects(for: self)
            }
        }
    }
    var allowDoubleClick = true
    var onDragStart: ((CGPoint) -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var onDragEnd: ((CGPoint) -> Void)?
    var onBringToFront: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if !isLocked && showHandCursor {
            addCursorRect(bounds, cursor: .openHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onContextMenu?(event)
            return
        }
        if allowDoubleClick && event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        guard !isLocked, let win = window else {
            onBringToFront?()
            return
        }

        let startScreenPoint = NSEvent.mouseLocation
        let threshold: CGFloat = 2.0
        var didStartDrag = false

        win.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] tracked, stop in
            guard let self, let tracked else {
                stop.pointee = true
                return
            }
            switch tracked.type {
            case .leftMouseDragged:
                let current = NSEvent.mouseLocation
                if !didStartDrag {
                    if hypot(current.x - startScreenPoint.x, current.y - startScreenPoint.y) >= threshold {
                        didStartDrag = true
                        self.onDragStart?(current)
                    }
                } else {
                    self.onDragMove?(current)
                }
            case .leftMouseUp:
                if didStartDrag {
                    self.onDragEnd?(NSEvent.mouseLocation)
                } else {
                    self.onBringToFront?()
                }
                stop.pointee = true
            default:
                break
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onContextMenu?(event)
    }
}

// MARK: - AppKit Multi-Edge Resize Border Overlay View

struct StickyResizeBorderOverlayView: NSViewRepresentable {
    let isEnabled: Bool
    let onResizeStart: (StickyResizeEdge) -> Void
    let onResizeDelta: (CGSize) -> Void
    let onResizeEnd: () -> Void

    func makeNSView(context: Context) -> StickyResizeBorderNSView {
        let view = StickyResizeBorderNSView()
        view.isEnabled = isEnabled
        view.onResizeStart = onResizeStart
        view.onResizeDelta = onResizeDelta
        view.onResizeEnd = onResizeEnd
        return view
    }

    func updateNSView(_ nsView: StickyResizeBorderNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onResizeStart = onResizeStart
        nsView.onResizeDelta = onResizeDelta
        nsView.onResizeEnd = onResizeEnd
    }
}

final class StickyResizeBorderNSView: NSView {
    var isEnabled = true {
        didSet {
            if oldValue != isEnabled {
                window?.invalidateCursorRects(for: self)
            }
        }
    }
    var onResizeStart: ((StickyResizeEdge) -> Void)?
    var onResizeDelta: ((CGSize) -> Void)?
    var onResizeEnd: (() -> Void)?

    private var lastInvalidatedBounds: CGRect = .zero

    private static let nwseCursor: NSCursor = makeDiagonalResizeCursor(nwse: true)
    private static let neswCursor: NSCursor = makeDiagonalResizeCursor(nwse: false)

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        if lastInvalidatedBounds != bounds {
            lastInvalidatedBounds = bounds
            window?.invalidateCursorRects(for: self)
        }
    }

    private func resizeRegions() -> [(edge: StickyResizeEdge, rect: CGRect)] {
        let inset = StickyLayoutGeometry.shadowInset
        let cardRect = bounds.insetBy(dx: inset, dy: inset)
        guard cardRect.width > 36, cardRect.height > StickyLayoutGeometry.collapsedHeight + 16 else {
            return []
        }
        let headerBottomY = cardRect.maxY - StickyLayoutGeometry.collapsedHeight
        let sideHeight = max(0, headerBottomY - (cardRect.minY + 12))
        let bottomWidth = max(0, cardRect.width - 24)
        return [
            (.bottomRight, CGRect(x: cardRect.maxX - 12, y: cardRect.minY - 6, width: 18, height: 18)),
            (.bottomLeft, CGRect(x: cardRect.minX - 6, y: cardRect.minY - 6, width: 18, height: 18)),
            (.bottom, CGRect(x: cardRect.minX + 12, y: cardRect.minY - 5, width: bottomWidth, height: 10)),
            (.right, CGRect(x: cardRect.maxX - 5, y: cardRect.minY + 12, width: 10, height: sideHeight)),
            (.left, CGRect(x: cardRect.minX - 5, y: cardRect.minY + 12, width: 10, height: sideHeight))
        ]
    }

    private func edge(at localPoint: NSPoint) -> StickyResizeEdge? {
        for region in resizeRegions() where region.rect.width > 0 && region.rect.height > 0 {
            if region.rect.contains(localPoint) {
                return region.edge
            }
        }
        return nil
    }

    private func cursor(for edge: StickyResizeEdge) -> NSCursor {
        switch edge {
        case .left, .right:
            return .resizeLeftRight
        case .bottom:
            return .resizeUpDown
        case .bottomRight:
            if #available(macOS 15.0, *) {
                return .frameResize(position: .bottomRight, directions: .all)
            }
            return Self.nwseCursor
        case .bottomLeft:
            if #available(macOS 15.0, *) {
                return .frameResize(position: .bottomLeft, directions: .all)
            }
            return Self.neswCursor
        }
    }

    private static func makeDiagonalResizeCursor(nwse: Bool) -> NSCursor {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.translateBy(x: 8, y: 8)
            cg.rotate(by: nwse ? -CGFloat.pi / 4 : CGFloat.pi / 4)

            let path = CGMutablePath()
            // Double-headed arrow shaft + triangular heads
            path.move(to: CGPoint(x: -6.2, y: 0))
            path.addLine(to: CGPoint(x: -3.0, y: 3.1))
            path.addLine(to: CGPoint(x: -3.0, y: 1.0))
            path.addLine(to: CGPoint(x: 3.0, y: 1.0))
            path.addLine(to: CGPoint(x: 3.0, y: 3.1))
            path.addLine(to: CGPoint(x: 6.2, y: 0))
            path.addLine(to: CGPoint(x: 3.0, y: -3.1))
            path.addLine(to: CGPoint(x: 3.0, y: -1.0))
            path.addLine(to: CGPoint(x: -3.0, y: -1.0))
            path.addLine(to: CGPoint(x: -3.0, y: -3.1))
            path.closeSubpath()

            cg.addPath(path)
            cg.setLineWidth(1.6)
            cg.setLineJoin(.round)
            cg.setStrokeColor(NSColor.white.cgColor)
            cg.strokePath()

            cg.addPath(path)
            cg.setFillColor(NSColor.black.cgColor)
            cg.fillPath()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 8, y: 8))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled, let superview else { return nil }
        let local = convert(point, from: superview)
        return edge(at: local) != nil ? self : nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard isEnabled else { return }
        for region in resizeRegions() where region.rect.width > 0 && region.rect.height > 0 {
            addCursorRect(region.rect, cursor: cursor(for: region.edge))
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let win = window else { return }
        let local = convert(event.locationInWindow, from: nil)
        guard let activeEdge = edge(at: local) else { return }

        let start = NSEvent.mouseLocation
        cursor(for: activeEdge).push()
        defer { NSCursor.pop() }

        onResizeStart?(activeEdge)

        win.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] tracked, stop in
            guard let self, let tracked else {
                stop.pointee = true
                return
            }
            switch tracked.type {
            case .leftMouseDragged:
                let current = NSEvent.mouseLocation
                // Raw Cocoa screen-coordinate delta (+x right, +y up).
                let delta = CGSize(width: current.x - start.x, height: current.y - start.y)
                self.onResizeDelta?(delta)
            case .leftMouseUp:
                self.onResizeEnd?()
                stop.pointee = true
            default:
                break
            }
        }
    }
}

// MARK: - Exterior 9-Slice GPU Card Shadow View

/// Renders an exterior drop shadow into a cached 9-slice `CALayer.contents` texture
/// so live resizing stretches smoothly on the GPU with zero per-frame CPU Gaussian blur.
private struct StickyCardShadowView: NSViewRepresentable {
    let cornerRadius: CGFloat
    let shadowStyle: StickyShadowStyle

    func makeNSView(context: Context) -> StickyCardShadowNSView {
        let view = StickyCardShadowNSView()
        view.cornerRadius = cornerRadius
        view.shadowStyle = shadowStyle
        return view
    }

    func updateNSView(_ nsView: StickyCardShadowNSView, context: Context) {
        nsView.cornerRadius = cornerRadius
        nsView.shadowStyle = shadowStyle
    }
}

private final class StickyCardShadowNSView: NSView {
    private struct ShadowCacheKey: Hashable {
        let radiusHalfPt: Int
        let style: StickyShadowStyle
        let scaleMilli: Int
        let exactWidthHalfPt: Int
        let exactHeightHalfPt: Int
    }

    private static var imageCache: [ShadowCacheKey: (image: CGImage, center: CGRect, scale: CGFloat)] = [:]

    var cornerRadius: CGFloat = 10 {
        didSet {
            if abs(oldValue - cornerRadius) > 0.2 { updateShadowIfNeeded() }
        }
    }
    var shadowStyle: StickyShadowStyle = .soft {
        didSet {
            if oldValue != shadowStyle { updateShadowIfNeeded() }
        }
    }

    private var appliedCacheKey: ShadowCacheKey?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.shouldRasterize = false
        layer?.contentsGravity = .resize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        updateShadowIfNeeded()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateShadowIfNeeded()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateShadowIfNeeded()
    }

    private func updateShadowIfNeeded() {
        guard let layer else { return }
        guard shadowStyle != .none else {
            if appliedCacheKey != nil || layer.contents != nil {
                appliedCacheKey = nil
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.contents = nil
                CATransaction.commit()
            }
            return
        }
        guard bounds.width > 2, bounds.height > 2 else { return }

        let inset = StickyLayoutGeometry.shadowInset
        let scale = max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0, 1.0)
        let blur: CGFloat = (shadowStyle == .elevated) ? 14.0 : 8.0
        let yOffset: CGFloat = (shadowStyle == .elevated) ? -6.0 : -3.0
        let alpha: CGFloat = (shadowStyle == .elevated) ? 0.34 : 0.20

        let maxR = min(max(bounds.width - inset * 2, 0), max(bounds.height - inset * 2, 0)) * 0.5
        let clampedR = min(max(cornerRadius, 0), maxR)
        let capX = ceil(inset + clampedR + blur)
        let capY = ceil(inset + clampedR + blur + abs(yOffset))
        let templateW = 2 * capX + 4
        let templateH = 2 * capY + 4

        let useNineSlice = (bounds.width >= templateW && bounds.height >= templateH)
        let drawSize = useNineSlice
            ? CGSize(width: templateW, height: templateH)
            : CGSize(width: ceil(bounds.width * 2) * 0.5, height: ceil(bounds.height * 2) * 0.5)

        let key = ShadowCacheKey(
            radiusHalfPt: Int((clampedR * 2).rounded()),
            style: shadowStyle,
            scaleMilli: Int((scale * 1000).rounded()),
            exactWidthHalfPt: useNineSlice ? 0 : Int((drawSize.width * 2).rounded()),
            exactHeightHalfPt: useNineSlice ? 0 : Int((drawSize.height * 2).rounded())
        )
        guard appliedCacheKey != key else { return }
        appliedCacheKey = key

        let entry: (image: CGImage, center: CGRect, scale: CGFloat)
        if let cached = Self.imageCache[key] {
            entry = cached
        } else {
            let pixelW = max(1, Int((drawSize.width * scale).rounded()))
            let pixelH = max(1, Int((drawSize.height * scale).rounded()))
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelW,
                pixelsHigh: pixelH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else { return }
            rep.size = drawSize

            guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            let cg = ctx.cgContext
            cg.clear(CGRect(origin: .zero, size: drawSize))

            let cardRect = CGRect(origin: .zero, size: drawSize).insetBy(dx: inset, dy: inset)
            if cardRect.width > 2, cardRect.height > 2 {
                let r = min(max(clampedR, 0), min(cardRect.width, cardRect.height) * 0.5)
                let cardPath = CGPath(roundedRect: cardRect, cornerWidth: r, cornerHeight: r, transform: nil)

                let outsideClip = CGMutablePath()
                outsideClip.addRect(CGRect(origin: .zero, size: drawSize))
                outsideClip.addPath(cardPath)

                cg.saveGState()
                cg.addPath(outsideClip)
                cg.clip(using: .evenOdd)
                cg.setShadow(
                    offset: CGSize(width: 0, height: yOffset),
                    blur: blur,
                    color: NSColor.black.withAlphaComponent(alpha).cgColor
                )
                cg.setFillColor(NSColor.black.cgColor)
                cg.addPath(cardPath)
                cg.fillPath()
                cg.restoreGState()
            }
            NSGraphicsContext.restoreGraphicsState()

            guard let cgImage = rep.cgImage else { return }
            let center = useNineSlice
                ? CGRect(
                    x: capX / templateW,
                    y: capY / templateH,
                    width: (templateW - 2 * capX) / templateW,
                    height: (templateH - 2 * capY) / templateH
                )
                : CGRect(x: 0, y: 0, width: 1, height: 1)

            if Self.imageCache.count > 24 {
                Self.imageCache.removeAll()
            }
            let created = (image: cgImage, center: center, scale: scale)
            Self.imageCache[key] = created
            entry = created
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = entry.image
        layer.contentsScale = entry.scale
        layer.contentsGravity = .resize
        layer.contentsCenter = entry.center
        CATransaction.commit()
    }
}

// MARK: - Live Desktop Host View

struct StickyNoteHostView: View {
    @ObservedObject var viewModel: StickyNoteViewModel

    var body: some View {
        let resolved = StickyResolvedAppearance.resolve(
            entry: viewModel.entry,
            settings: viewModel.settings,
            noteState: viewModel.noteState
        )
        ZStack {
            StickyCardShadowView(
                cornerRadius: resolved.cornerRadius,
                shadowStyle: resolved.shadowStyle
            )
            StickyNoteCardView(
                entry: viewModel.entry,
                settings: viewModel.settings,
                noteState: viewModel.noteState,
                isPreview: false,
                viewModel: viewModel
            )
            .padding(StickyLayoutGeometry.shadowInset)
            StickyResizeBorderOverlayView(
                isEnabled: !viewModel.noteState.isCollapsed && !viewModel.noteState.isLocked,
                onResizeStart: { viewModel.onResizeStart?($0) },
                onResizeDelta: { viewModel.onResizeDelta?($0) },
                onResizeEnd: { viewModel.onResizeEnd?() }
            )
        }
    }
}

// MARK: - Customizable Sticky Note Card View

struct StickyNoteCardView: View {
    let entry: Entry
    let settings: BubbleSettings
    let noteState: StickyNoteState
    var isPreview: Bool = false
    var viewModel: StickyNoteViewModel? = nil

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false
    @State private var isCustomizeOpen = false

    private var appearance: StickyResolvedAppearance {
        StickyResolvedAppearance.resolve(entry: entry, settings: settings, noteState: noteState)
    }

    private var isLightBg: Bool {
        StickyColor.isLight(appearance.colorHex)
    }

    private var inkColor: Color {
        StickyColor.resolvedInkColor(
            backgroundHex: appearance.colorHex,
            mode: appearance.inkMode,
            customHex: appearance.customInkColorHex
        )
    }

    private var inkNSColor: NSColor {
        StickyColor.resolvedInkNSColor(
            backgroundHex: appearance.colorHex,
            mode: appearance.inkMode,
            customHex: appearance.customInkColorHex
        )
    }

    private var effectiveFillOpacity: Double {
        if reduceTransparency { return 1.0 }
        let base = appearance.opacity
        switch appearance.surfaceStyle {
        case .paper:
            return base
        case .frosted:
            return min(max(base * 0.62, 0.14), 0.86)
        case .translucent:
            return appearance.backdropBlurEnabled ? min(max(base * 0.78, 0.12), 0.92) : base
        case .minimal:
            return base * 0.90
        }
    }

    private var showFullHeaderControls: Bool {
        !isPreview && (isHovered || isCustomizeOpen)
    }

    private var headerFadeBaseColor: Color {
        let showHeaderBg: Bool = switch appearance.headerStyle {
        case .classic: true
        case .subtle: false
        case .hoverOnly: isHovered || isCustomizeOpen || noteState.isCollapsed
        }
        if showHeaderBg {
            return StickyColor.headerColor(for: appearance.colorHex)
                .opacity(effectiveFillOpacity * (appearance.headerStyle == .classic ? 0.96 : 0.72))
        }
        return BubbleColor.color(appearance.colorHex).opacity(effectiveFillOpacity)
    }

    private var shadowRadius: CGFloat {
        switch appearance.shadowStyle {
        case .none: 0
        case .soft: 8
        case .elevated: 14
        }
    }

    private var shadowOpacity: Double {
        switch appearance.shadowStyle {
        case .none: 0
        case .soft: 0.20
        case .elevated: 0.34
        }
    }

    private var shadowYOffset: CGFloat {
        switch appearance.shadowStyle {
        case .none: 0
        case .soft: 3
        case .elevated: 7
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)

        ZStack(alignment: .bottomTrailing) {
            if appearance.backdropBlurEnabled && !reduceTransparency {
                StickyVisualEffectView(
                    isLightBackground: isLightBg,
                    cornerRadius: appearance.cornerRadius
                )
            }

            ZStack {
                BubbleColor.color(appearance.colorHex)
                    .opacity(effectiveFillOpacity)

                if appearance.ruledLinesEnabled && !noteState.isCollapsed {
                    ruledLinesOverlay
                }

                if !isPreview, let viewModel {
                    StickyDragInteractionView(
                        isLocked: viewModel.noteState.isLocked,
                        showHandCursor: false,
                        allowDoubleClick: false,
                        onDragStart: { viewModel.onDragStart?($0) },
                        onDragMove: { viewModel.onDragMove?($0) },
                        onDragEnd: { viewModel.onDragEnd?($0) },
                        onBringToFront: { viewModel.onBringToFront?() },
                        onDoubleClick: {},
                        onContextMenu: { viewModel.onContextMenu?($0) }
                    )
                }

                VStack(alignment: .leading, spacing: 0) {
                    headerStrip
                    if !noteState.isCollapsed {
                        bodySection
                    }
                }
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: appearance.showBorder ? 0.9 : 0)
            )
            .shadow(
                color: .black.opacity(isPreview ? shadowOpacity : 0),
                radius: isPreview ? shadowRadius : 0,
                x: 0,
                y: isPreview ? shadowYOffset : 0
            )

            if !isPreview && !noteState.isCollapsed && !noteState.isLocked {
                resizeGrip
            }
        }
        .onHover { hovering in
            guard viewModel?.isInteracting != true else { return }
            isHovered = hovering
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(entry.title), sticky note")
    }

    private var borderColor: Color {
        guard appearance.showBorder else { return .clear }
        if appearance.surfaceStyle == .minimal {
            return inkColor.opacity(0.14)
        }
        return isLightBg ? Color.black.opacity(0.14) : Color.white.opacity(0.20)
    }

    // MARK: Header Strip

    @ViewBuilder
    private var headerStrip: some View {
        let showHeaderBg: Bool = switch appearance.headerStyle {
        case .classic: true
        case .subtle: false
        case .hoverOnly: isHovered || isCustomizeOpen || noteState.isCollapsed
        }

        HStack(spacing: 6) {
            if appearance.showCompleteButton {
                Button {
                    viewModel?.onToggleComplete?()
                } label: {
                    Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: isPreview ? 11 : 13, weight: .medium))
                        .foregroundStyle(inkColor.opacity(entry.done ? 0.9 : 0.65))
                }
                .buttonStyle(.plain)
                .disabled(isPreview)
                .help(entry.done ? "Reopen" : "Mark complete")
                .accessibilityLabel(entry.done ? "Reopen \(entry.title)" : "Mark \(entry.title) complete")
            }

            if appearance.showPriority && entry.effectivePriority == .high {
                Circle()
                    .fill(Color(red: 1.0, green: 0.25, blue: 0.20))
                    .frame(width: isPreview ? 6 : 7, height: isPreview ? 6 : 7)
                    .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 0.6))
                    .help("High priority")
                    .allowsHitTesting(false)
            }

            Text(entry.title.isEmpty ? "Untitled" : entry.title)
                .font(appearance.fontStyle.font(
                    size: isPreview ? max(10, appearance.fontSize * 0.85) : max(12, appearance.fontSize),
                    weight: .semibold
                ))
                .foregroundStyle(inkColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, isPreview ? 9 : 11)
        .frame(height: isPreview ? 26 : StickyLayoutGeometry.collapsedHeight)
        .background {
            ZStack {
                if showHeaderBg {
                    StickyColor.headerColor(for: appearance.colorHex)
                        .opacity(effectiveFillOpacity * (appearance.headerStyle == .classic ? 0.92 : 0.55))
                }
                if !isPreview, let viewModel {
                    StickyDragInteractionView(
                        isLocked: viewModel.noteState.isLocked,
                        onDragStart: { viewModel.onDragStart?($0) },
                        onDragMove: { viewModel.onDragMove?($0) },
                        onDragEnd: { viewModel.onDragEnd?($0) },
                        onBringToFront: { viewModel.onBringToFront?() },
                        onDoubleClick: { viewModel.onDoubleClickHeader?() },
                        onContextMenu: { viewModel.onContextMenu?($0) }
                    )
                }
            }
        }
        .overlay(alignment: .trailing) {
            if !isPreview {
                ZStack(alignment: .trailing) {
                    if !showFullHeaderControls && (noteState.isLocked || noteState.isCollapsed) {
                        HStack(spacing: 3) {
                            if noteState.isLocked {
                                Button {
                                    viewModel?.onUpdateState? { $0.isLocked = false }
                                } label: {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(inkColor.opacity(0.72))
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.plain)
                                .help("Unlock position & size")
                                .accessibilityLabel("Unlock sticky note")
                            }

                            if noteState.isCollapsed {
                                Button {
                                    viewModel?.onDoubleClickHeader?()
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(inkColor.opacity(0.75))
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.plain)
                                .help("Expand sticky note")
                                .accessibilityLabel("Expand sticky note")
                            }
                        }
                        .padding(.trailing, 8)
                        .padding(.leading, 14)
                        .frame(height: StickyLayoutGeometry.collapsedHeight - 2)
                        .background(
                            LinearGradient(
                                colors: [headerFadeBaseColor.opacity(0), headerFadeBaseColor, headerFadeBaseColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    }

                    HStack(spacing: 3) {
                        if noteState.isLocked {
                            Button {
                                viewModel?.onUpdateState? { $0.isLocked = false }
                            } label: {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(inkColor.opacity(0.72))
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("Unlock position & size")
                            .accessibilityLabel("Unlock sticky note")
                        }

                        Button {
                            isCustomizeOpen.toggle()
                        } label: {
                            Image(systemName: "paintpalette")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(inkColor.opacity(0.78))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("Customize this sticky note")
                        .accessibilityLabel("Customize sticky note")
                        .popover(isPresented: $isCustomizeOpen, arrowEdge: .bottom) {
                            if let viewModel {
                                StickyQuickCustomizeView(viewModel: viewModel)
                            }
                        }

                        Button {
                            viewModel?.onDoubleClickHeader?()
                        } label: {
                            Image(systemName: noteState.isCollapsed ? "chevron.down" : "chevron.up")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(inkColor.opacity(0.75))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help(noteState.isCollapsed ? "Expand sticky note" : "Collapse sticky note")
                        .accessibilityLabel(noteState.isCollapsed ? "Expand sticky note" : "Collapse sticky note")

                        Button {
                            viewModel?.onUnpin?()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(inkColor.opacity(0.68))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("Unpin from desktop")
                        .accessibilityLabel("Unpin from desktop")
                    }
                    .padding(.trailing, 8)
                    .padding(.leading, 18)
                    .frame(height: StickyLayoutGeometry.collapsedHeight - 2)
                    .background(
                        LinearGradient(
                            colors: [headerFadeBaseColor.opacity(0), headerFadeBaseColor, headerFadeBaseColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .opacity(showFullHeaderControls ? 1 : 0)
                    .allowsHitTesting(showFullHeaderControls)
                }
                .animation(.easeOut(duration: 0.14), value: showFullHeaderControls)
            }
        }
        .overlay(alignment: .bottom) {
            if !noteState.isCollapsed && appearance.headerStyle != .hoverOnly {
                Rectangle()
                    .fill(inkColor.opacity(appearance.headerStyle == .classic ? 0.12 : 0.07))
                    .frame(height: 0.75)
            }
        }
    }

    // MARK: Body (Metadata & Inline Notes)

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: isPreview ? 4 : 6) {
            if hasMetadataRow {
                metadataRow
            }

            if appearance.showNotes {
                if !isPreview, let viewModel {
                    ZStack(alignment: .topLeading) {
                        if viewModel.draftNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Click to add notes…")
                                .font(appearance.fontStyle.font(size: appearance.fontSize))
                                .foregroundStyle(inkColor.opacity(0.38))
                                .padding(.horizontal, 6)
                                .padding(.top, 5)
                                .allowsHitTesting(false)
                        }
                        StickyEditableTextView(
                            text: Binding(
                                get: { viewModel.draftNotes },
                                set: { viewModel.draftNotes = $0 }
                            ),
                            font: appearance.fontStyle.nsFont(size: appearance.fontSize),
                            textColor: inkNSColor,
                            isEditing: viewModel.isEditingNotes,
                            isLocked: viewModel.noteState.isLocked,
                            onEditingChanged: { editing in
                                viewModel.isEditingNotes = editing
                            },
                            onCommit: { text in
                                viewModel.onCommitNotes?(text)
                            },
                            onRequestKeyWindow: {
                                viewModel.onMakePanelKey?()
                            },
                            onDragStart: { cursor in
                                viewModel.onDragStart?(cursor)
                            },
                            onDragMove: { cursor in
                                viewModel.onDragMove?(cursor)
                            },
                            onDragEnd: { cursor in
                                viewModel.onDragEnd?(cursor)
                            },
                            registerFlushHook: { hook in
                                viewModel.flushTextHook = hook
                            }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let previewNotes = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(previewNotes.isEmpty ? "Bring lab notebook & calculator.\nReview chapters 4–5." : previewNotes)
                        .font(appearance.fontStyle.font(size: max(9.5, appearance.fontSize * 0.80)))
                        .foregroundStyle(inkColor.opacity(previewNotes.isEmpty ? 0.65 : 0.90))
                        .lineSpacing(2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, isPreview ? 9 : 11)
        .padding(.top, isPreview ? 5 : 7)
        .padding(.bottom, isPreview ? 7 : 10)
    }

    private var dueLabelText: (text: String, tint: Color)? {
        guard appearance.showDueDate, let due = entry.startsOn else { return nil }
        let days = DateText.calendar.dateComponents(
            [.day],
            from: DateText.startOfDay(.now),
            to: DateText.startOfDay(due)
        ).day ?? 0
        switch days {
        case ..<0:
            return ("\(-days)d overdue", Color(red: 0.86, green: 0.16, blue: 0.18))
        case 0:
            if let t = DateText.parseTime(entry.time) {
                return ("Today \(t.formatted(.dateTime.hour().minute()))", Color(red: 0.86, green: 0.44, blue: 0.04))
            }
            return ("Due today", Color(red: 0.86, green: 0.44, blue: 0.04))
        case 1:
            return ("Tomorrow", Color(red: 0.82, green: 0.48, blue: 0.05))
        default:
            return (DateText.dueLabel(due), inkColor.opacity(0.65))
        }
    }

    private var subjectAndTagSummary: String? {
        guard appearance.showMetadata else { return nil }
        var parts: [String] = []
        let trimmedSubject = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSubject.isEmpty { parts.append(trimmedSubject) }
        parts.append(contentsOf: entry.activeTags.prefix(2))
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var hasMetadataRow: Bool {
        dueLabelText != nil || subjectAndTagSummary != nil
    }

    private var metadataRow: some View {
        HStack(spacing: 6) {
            if let due = dueLabelText {
                Text(due.text)
                    .font(.system(size: isPreview ? 8.5 : 10, weight: .semibold))
                    .foregroundStyle(due.tint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(inkColor.opacity(isLightBg ? 0.08 : 0.14), in: Capsule())
                    .lineLimit(1)
            }
            if let meta = subjectAndTagSummary {
                Text(meta)
                    .font(.system(size: isPreview ? 8.5 : 10.5, weight: .medium))
                    .foregroundStyle(inkColor.opacity(0.68))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .allowsHitTesting(false)
    }

    // MARK: Ruled Lines & Resize Grip

    private var ruledLinesOverlay: some View {
        Canvas { context, size in
            let lineStep = max(18.0, CGFloat(appearance.fontSize) * 1.48)
            let startY = StickyLayoutGeometry.collapsedHeight + 24.0
            var path = Path()
            var y = startY
            while y < size.height - 8.0 {
                path.move(to: CGPoint(x: 10, y: y))
                path.addLine(to: CGPoint(x: size.width - 10, y: y))
                y += lineStep
            }
            context.stroke(path, with: .color(inkColor.opacity(isLightBg ? 0.10 : 0.13)), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }

    private var resizeGrip: some View {
        ZStack {
            if isHovered {
                Canvas { context, size in
                    var path = Path()
                    path.move(to: CGPoint(x: size.width - 12, y: size.height - 4))
                    path.addLine(to: CGPoint(x: size.width - 4, y: size.height - 12))
                    path.move(to: CGPoint(x: size.width - 8, y: size.height - 4))
                    path.addLine(to: CGPoint(x: size.width - 4, y: size.height - 8))
                    context.stroke(path, with: .color(inkColor.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: 18, height: 18)
        .padding(2)
        .allowsHitTesting(false)
    }
}

// MARK: - Per-Sticky Quick Customization Popover

struct StickyQuickCustomizeView: View {
    @ObservedObject var viewModel: StickyNoteViewModel

    private var state: StickyNoteState { viewModel.noteState }
    private var globalSticky: StickySettings { viewModel.settings.sticky }

    private var effectiveOpacity: Double {
        state.opacity ?? globalSticky.opacity
    }

    private var effectiveFontSize: Double {
        state.fontSize ?? globalSticky.fontSize
    }

    private var effectiveCornerRadius: Double {
        state.cornerRadius ?? globalSticky.cornerRadius
    }

    private var effectiveColorHex: String {
        StickyResolvedAppearance.resolve(
            entry: viewModel.entry,
            settings: viewModel.settings,
            noteState: state
        ).colorHex
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Customize Sticky")
                        .font(.headline)
                    Spacer()
                    if state.hasVisualOverrides {
                        Button("Reset") {
                            viewModel.onResetState?()
                        }
                        .controlSize(.small)
                    }
                }

                // Color Section
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Color")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Default") {
                            viewModel.onUpdateState? { $0.colorHex = nil }
                        }
                        .font(.caption2)
                        .disabled(state.colorHex == nil)
                    }
                    WrapLayout(spacing: 7, lineSpacing: 7) {
                        ForEach(StickyColor.swatches) { swatch in
                            swatchButton(
                                hex: swatch.hex,
                                label: swatch.name,
                                size: 20,
                                isSelected: state.colorHex == swatch.hex
                            ) {
                                viewModel.onUpdateState? { $0.colorHex = swatch.hex }
                            }
                        }
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { BubbleColor.color(effectiveColorHex) },
                                set: { picked in
                                    if let hex = BubbleColor.hex(from: picked) {
                                        viewModel.onUpdateState? { $0.colorHex = hex }
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .help("Pick any custom color")
                    }
                }

                Divider()

                // Opacity / Transparency
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Transparency")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((effectiveOpacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if state.opacity != nil {
                            Button("Default") {
                                viewModel.onUpdateState? { $0.opacity = nil }
                            }
                            .font(.caption2)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { effectiveOpacity },
                            set: { val in viewModel.onUpdateState? { $0.opacity = val } }
                        ),
                        in: StickySettings.opacityRange
                    )
                }

                // Surface Style
                HStack {
                    Text("Surface")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Surface", selection: Binding(
                        get: { state.surfaceStyle },
                        set: { val in viewModel.onUpdateState? { $0.surfaceStyle = val } }
                    )) {
                        Text("Default (\(globalSticky.surfaceStyle.title))").tag(StickySurfaceStyle?.none)
                        ForEach(StickySurfaceStyle.allCases) { style in
                            Text(style.title).tag(StickySurfaceStyle?.some(style))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 158)
                }

                // Font Style & Size
                HStack {
                    Text("Font")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Font", selection: Binding(
                        get: { state.fontStyle },
                        set: { val in viewModel.onUpdateState? { $0.fontStyle = val } }
                    )) {
                        Text("Default (\(globalSticky.fontStyle.title))").tag(StickyFontStyle?.none)
                        ForEach(StickyFontStyle.allCases) { style in
                            Text(style.title).tag(StickyFontStyle?.some(style))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 158)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Text Size")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(effectiveFontSize.rounded())) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if state.fontSize != nil {
                            Button("Default") {
                                viewModel.onUpdateState? { $0.fontSize = nil }
                            }
                            .font(.caption2)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { effectiveFontSize },
                            set: { val in viewModel.onUpdateState? { $0.fontSize = val } }
                        ),
                        in: StickySettings.fontSizeRange,
                        step: 1
                    )
                }

                // Ink Color
                HStack {
                    Text("Ink")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Ink", selection: Binding(
                        get: { state.inkMode },
                        set: { val in viewModel.onUpdateState? { $0.inkMode = val } }
                    )) {
                        Text("Default (\(globalSticky.inkMode.title))").tag(StickyInkMode?.none)
                        ForEach(StickyInkMode.allCases) { mode in
                            Text(mode.title).tag(StickyInkMode?.some(mode))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 128)

                    if (state.inkMode ?? globalSticky.inkMode) == .custom {
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { BubbleColor.color(state.customInkColorHex ?? globalSticky.customInkColorHex) },
                                set: { picked in
                                    if let hex = BubbleColor.hex(from: picked) {
                                        viewModel.onUpdateState? {
                                            $0.inkMode = .custom
                                            $0.customInkColorHex = hex
                                        }
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                    }
                }

                // Corner Radius & Ruled Lines
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Corners")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(effectiveCornerRadius.rounded())) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if state.cornerRadius != nil {
                            Button("Default") {
                                viewModel.onUpdateState? { $0.cornerRadius = nil }
                            }
                            .font(.caption2)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { effectiveCornerRadius },
                            set: { val in viewModel.onUpdateState? { $0.cornerRadius = val } }
                        ),
                        in: StickySettings.cornerRadiusRange,
                        step: 1
                    )
                }

                Divider()

                Toggle("Ruled Notebook Lines", isOn: Binding(
                    get: { state.ruledLinesEnabled ?? globalSticky.ruledLinesEnabled },
                    set: { val in viewModel.onUpdateState? { $0.ruledLinesEnabled = val } }
                ))
                .font(.caption)

                Toggle("Float Above Windows", isOn: Binding(
                    get: { state.floatAboveWindows ?? viewModel.settings.floatAboveWindows },
                    set: { val in viewModel.onUpdateState? { $0.floatAboveWindows = val } }
                ))
                .font(.caption)

                Toggle("Lock Position & Size", isOn: Binding(
                    get: { state.isLocked },
                    set: { val in viewModel.onUpdateState? { $0.isLocked = val } }
                ))
                .font(.caption)

                Toggle("Collapse Note", isOn: Binding(
                    get: { state.isCollapsed },
                    set: { _ in viewModel.onDoubleClickHeader?() }
                ))
                .font(.caption)
            }
            .padding(14)
        }
        .frame(width: 288, height: 420)
    }
}

// MARK: - Live Sticky Preview Card for EntryEditor

struct StickyPreviewBadge: View {
    let entry: Entry
    let settings: BubbleSettings
    var noteState: StickyNoteState = StickyNoteState()

    var body: some View {
        let resolved = StickyResolvedAppearance.resolve(entry: entry, settings: settings, noteState: noteState)
        let width = Int(settings.sticky.defaultWidth.rounded())
        let height = Int(settings.sticky.defaultHeight.rounded())
        HStack(spacing: 12) {
            ZStack {
                LiquidGlassStudioBackdrop(cellSize: 16)
                StickyNoteCardView(
                    entry: entry,
                    settings: settings,
                    noteState: noteState,
                    isPreview: true
                )
                .frame(width: 82, height: 64)
            }
            .frame(width: 96, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.isEmpty ? "Untitled sticky" : entry.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("\(width)×\(height) pt sticky · \(StickyColor.displayName(for: resolved.colorHex)) · \(Int((resolved.opacity * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Desktop sticky preview, \(width) by \(height) points")
    }
}
