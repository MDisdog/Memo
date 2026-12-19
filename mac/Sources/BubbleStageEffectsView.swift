import AppKit
import CoreGraphics

// MARK: - Plateau Meniscus, Septum & Pop Burst Overlay

/// Renders realistic liquid-film Plateau menisci (at screen edges and between touching bubbles),
/// iridescent shared septa with caustic blooms, and droplet pop bursts.
final class BubbleCohesionOverlayView: NSView {
    var stageOrigin: CGPoint = .zero
    var stageDesktopRect: CGRect = .zero
    var layout: StageCohesionLayout = StageCohesionLayout()
    var glassOpacity: Double = 0.20
    var popBursts: [BubblePopBurst] = []
    var reduceTransparency: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    private var lastDirtyRect: CGRect = .null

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

    private func toStage(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: pt.x - stageOrigin.x, y: pt.y - stageOrigin.y)
    }

    /// Invalidates only the padded bounding union of active menisci, pop bursts, and the previous dirty rect.
    func invalidateChangedRegions() {
        var nextRect = CGRect.null
        let pad: CGFloat = 48.0

        for edge in layout.edgeMenisci where edge.strength > 0.02 {
            let wPt = toStage(edge.wallPoint)
            let cPt = toStage(edge.visualCenter)
            let extent = edge.chordHalfWidth + min(max(edge.radius * 0.35, 16.0), 40.0) + pad
            let r = CGRect(
                x: min(wPt.x, cPt.x) - extent,
                y: min(wPt.y, cPt.y) - extent,
                width: abs(wPt.x - cPt.x) + extent * 2.0,
                height: abs(wPt.y - cPt.y) + extent * 2.0
            )
            nextRect = nextRect.union(r)
        }

        for pair in layout.pairMenisci where pair.strength > 0.02 {
            let mid = toStage(pair.midpoint)
            let span = max(pair.chordHalfWidth, min(pair.radiusA, pair.radiusB) * 0.5) + pair.gap * 0.5 + pad
            let r = CGRect(
                x: mid.x - span,
                y: mid.y - span,
                width: span * 2.0,
                height: span * 2.0
            )
            nextRect = nextRect.union(r)
        }

        for burst in popBursts {
            let c = toStage(burst.center)
            let span = burst.radius * 1.85 + pad
            let r = CGRect(x: c.x - span, y: c.y - span, width: span * 2.0, height: span * 2.0)
            nextRect = nextRect.union(r)
        }

        let unionRect = lastDirtyRect.union(nextRect).intersection(bounds)
        lastDirtyRect = nextRect.intersection(bounds)

        if !unionRect.isNull && !unionRect.isEmpty {
            setNeedsDisplay(unionRect)
        }
    }

    private static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let span = edge1 - edge0
        guard abs(span) > 1e-6 else { return x >= edge1 ? 1 : 0 }
        let t = min(max((x - edge0) / span, 0), 1)
        return t * t * (3.0 - 2.0 * t)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }

        if !layout.edgeMenisci.isEmpty || !layout.pairMenisci.isEmpty {
            cg.saveGState()
            if !stageDesktopRect.isEmpty {
                cg.clip(to: stageDesktopRect)
            }
            for edge in layout.edgeMenisci {
                drawEdgeMeniscus(edge, in: cg)
            }
            for pair in layout.pairMenisci {
                drawPairMeniscus(pair, in: cg)
            }
            cg.restoreGState()
        }

        for burst in popBursts {
            drawPopBurst(burst, in: cg)
        }
    }

    // MARK: Unified Screen-Edge Meniscus Drawing

    private func drawEdgeMeniscus(_ edge: EdgeMeniscusGeometry, in cg: CGContext) {
        let rawStrength = min(max(edge.strength, 0), 1)
        guard rawStrength > 0.02 else { return }

        let s = Self.smoothstep(0, 1, rawStrength)
        let contactBlend = min(max(edge.contactBlend, 0), 1)
        let c = toStage(edge.visualCenter)
        let wPt = toStage(edge.wallPoint)
        let r = edge.radius
        let n = edge.outwardNormal
        let t = edge.tangent
        let tintNS = BubbleColor.isClear(edge.colorHex)
            ? NSColor(srgbRed: 0.78, green: 0.90, blue: 1.0, alpha: 1.0)
            : BubbleColor.nsColor(edge.colorHex)

        let gapOut = max(0, edge.wallDistance - r)
        let w = edge.chordHalfWidth
        let isContact = contactBlend > 0.01 && w > 0.25

        // No floating bridge across empty air: only whisper-thin capillary kiss within 4.5 pt
        if !isContact && gapOut >= 4.5 {
            return
        }

        let baseAngle = atan2(n.dy, n.dx)
        let baseTheta: CGFloat = (edge.wallDistance < r && w > 0.1)
            ? atan2(w, max(edge.wallDistance, 0.001))
            : 0
        let theta = min(baseTheta + edge.filletArc, .pi * 0.45)

        let cosT = cos(theta)
        let sinT = sin(theta)
        let aPos = CGPoint(
            x: c.x + (n.dx * cosT + t.dx * sinT) * r,
            y: c.y + (n.dy * cosT + t.dy * sinT) * r
        )
        let aNeg = CGPoint(
            x: c.x + (n.dx * cosT - t.dx * sinT) * r,
            y: c.y + (n.dy * cosT - t.dy * sinT) * r
        )

        let flare = min(max(r * 0.075, 2.5), 6.5)
            * (0.40 + 0.60 * s)
            * (1.0 - 0.45 * min(gapOut / 4.5, 1.0))
        let wallHalfSpan = w + flare
        let fPos = CGPoint(x: wPt.x + t.dx * wallHalfSpan, y: wPt.y + t.dy * wallHalfSpan)
        let fNeg = CGPoint(x: wPt.x - t.dx * wallHalfSpan, y: wPt.y - t.dy * wallHalfSpan)

        // Exact C1 circle tangent vectors pointing toward the wall
        let tanAPos = CGVector(dx: n.dx * sinT - t.dx * cosT, dy: n.dy * sinT - t.dy * cosT)
        let tanANeg = CGVector(dx: n.dx * sinT + t.dx * cosT, dy: n.dy * sinT + t.dy * cosT)

        let dWallA = max(edge.wallDistance - r * cosT, 1.0)
        let span = hypot(fPos.x - aPos.x, fPos.y - aPos.y)
        let waistFloor = w > 0.5 ? w * 0.84 : max(1.4, r * 0.05 * s)
        let maxHForWall = dWallA * 0.72 / max(sinT, 0.15)
        let maxHForWaist = max(1.0, (r * sinT - waistFloor) / max(cosT, 0.22))
        let h1 = min(span * 0.42, min(maxHForWall, maxHForWaist))
        let h2 = min(span * 0.44, max(flare * 0.68, 2.0))

        let c1Pos = CGPoint(x: aPos.x + tanAPos.dx * h1, y: aPos.y + tanAPos.dy * h1)
        let c2Pos = CGPoint(x: fPos.x - t.dx * h2, y: fPos.y - t.dy * h2)
        let c1Neg = CGPoint(x: aNeg.x + tanANeg.dx * h1, y: aNeg.y + tanANeg.dy * h1)
        let c2Neg = CGPoint(x: fNeg.x + t.dx * h2, y: fNeg.y + t.dy * h2)

        let glassAlphaScale: CGFloat = reduceTransparency ? 0.55 : 1.0
        let kissFade: CGFloat = isContact ? 1.0 : pow(max(0, 1.0 - gapOut / 4.5), 2.0) * 0.42

        if isContact {
            let jPos = CGPoint(x: wPt.x + t.dx * w, y: wPt.y + t.dy * w)
            let jNeg = CGPoint(x: wPt.x - t.dx * w, y: wPt.y - t.dy * w)

            let pocketPos = CGMutablePath()
            pocketPos.move(to: aPos)
            pocketPos.addCurve(to: fPos, control1: c1Pos, control2: c2Pos)
            pocketPos.addLine(to: jPos)
            pocketPos.addArc(
                center: c,
                radius: r,
                startAngle: baseAngle + baseTheta,
                endAngle: baseAngle + theta,
                clockwise: false
            )
            pocketPos.closeSubpath()

            let pocketNeg = CGMutablePath()
            pocketNeg.move(to: aNeg)
            pocketNeg.addCurve(to: fNeg, control1: c1Neg, control2: c2Neg)
            pocketNeg.addLine(to: jNeg)
            pocketNeg.addArc(
                center: c,
                radius: r,
                startAngle: baseAngle - baseTheta,
                endAngle: baseAngle - theta,
                clockwise: true
            )
            pocketNeg.closeSubpath()

            let pocketColors = [
                NSColor.white.withAlphaComponent(0.14 * s * glassAlphaScale).cgColor,
                tintNS.withAlphaComponent(0.09 * s * glassAlphaScale).cgColor,
                NSColor.clear.cgColor
            ] as CFArray

            for (pocket, centerPt) in [(pocketPos, jPos), (pocketNeg, jNeg)] {
                cg.saveGState()
                cg.addPath(pocket)
                cg.clip()
                if let grad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: pocketColors,
                    locations: [0.0, 0.50, 1.0]
                ) {
                    cg.drawRadialGradient(
                        grad,
                        startCenter: centerPt,
                        startRadius: 0,
                        endCenter: centerPt,
                        endRadius: max(flare * 1.25, 6.0),
                        options: [.drawsAfterEndLocation]
                    )
                }
                cg.restoreGState()
            }

            // Subtle inward glass-fold Fresnel band inside the bubble along the wall contact
            let seamAlpha = contactBlend * s
            let foldDepth: CGFloat = 4.0
            let bubbleCircle = CGPath(
                ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2.0, height: r * 2.0),
                transform: nil
            )
            let foldBand = CGMutablePath()
            foldBand.move(to: jNeg)
            foldBand.addLine(to: jPos)
            foldBand.addLine(to: CGPoint(x: jPos.x - n.dx * foldDepth, y: jPos.y - n.dy * foldDepth))
            foldBand.addLine(to: CGPoint(x: jNeg.x - n.dx * foldDepth, y: jNeg.y - n.dy * foldDepth))
            foldBand.closeSubpath()

            cg.saveGState()
            cg.addPath(bubbleCircle)
            cg.clip()
            cg.addPath(foldBand)
            cg.clip()
            if let foldGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    tintNS.withAlphaComponent(0.09 * seamAlpha * glassAlphaScale).cgColor,
                    NSColor.white.withAlphaComponent(0.04 * seamAlpha * glassAlphaScale).cgColor,
                    NSColor.clear.cgColor
                ] as CFArray,
                locations: [0.0, 0.45, 1.0]
            ) {
                cg.drawLinearGradient(
                    foldGrad,
                    start: wPt,
                    end: CGPoint(x: wPt.x - n.dx * foldDepth, y: wPt.y - n.dy * foldDepth),
                    options: []
                )
            }
            cg.restoreGState()
        } else {
            let bridge = CGMutablePath()
            bridge.move(to: aPos)
            bridge.addCurve(to: fPos, control1: c1Pos, control2: c2Pos)
            bridge.addLine(to: fNeg)
            bridge.addCurve(to: aNeg, control1: c2Neg, control2: c1Neg)
            bridge.addArc(
                center: c,
                radius: r,
                startAngle: baseAngle - theta,
                endAngle: baseAngle + theta,
                clockwise: false
            )
            bridge.closeSubpath()

            cg.saveGState()
            cg.addPath(bridge)
            cg.clip()
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    NSColor.white.withAlphaComponent(0.14 * s * kissFade * glassAlphaScale).cgColor,
                    tintNS.withAlphaComponent(0.08 * s * kissFade * glassAlphaScale).cgColor,
                    NSColor.clear.cgColor
                ] as CFArray,
                locations: [0.0, 0.55, 1.0]
            ) {
                cg.drawRadialGradient(
                    grad,
                    startCenter: wPt,
                    startRadius: 0,
                    endCenter: wPt,
                    endRadius: max(wallHalfSpan, gapOut + 6.0),
                    options: [.drawsAfterEndLocation]
                )
            }
            cg.restoreGState()
        }

        // Concave wetting meniscus rims
        let meniscusCurves = CGMutablePath()
        meniscusCurves.move(to: aPos)
        meniscusCurves.addCurve(to: fPos, control1: c1Pos, control2: c2Pos)
        meniscusCurves.move(to: aNeg)
        meniscusCurves.addCurve(to: fNeg, control1: c1Neg, control2: c2Neg)

        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        let rimAlpha = s * kissFade
        cg.addPath(meniscusCurves)
        cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.11 * rimAlpha).cgColor)
        cg.setLineWidth(1.1)
        cg.strokePath()

        cg.addPath(meniscusCurves)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.60 * rimAlpha).cgColor)
        cg.setLineWidth(0.85)
        cg.strokePath()

        // Wall contact filament & lighting-modulated corner catch-lights
        let seamAlpha = contactBlend * s
        if isContact && seamAlpha > 0.01 {
            let seamHalf = w + flare * 0.35
            let seamPath = CGMutablePath()
            seamPath.move(to: CGPoint(x: wPt.x - t.dx * seamHalf, y: wPt.y - t.dy * seamHalf))
            seamPath.addLine(to: CGPoint(x: wPt.x + t.dx * seamHalf, y: wPt.y + t.dy * seamHalf))

            cg.addPath(seamPath)
            cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.13 * seamAlpha).cgColor)
            cg.setLineWidth(0.75)
            cg.strokePath()

            if !reduceTransparency {
                cg.addPath(seamPath)
                cg.setStrokeColor(tintNS.withAlphaComponent(0.18 * seamAlpha).cgColor)
                cg.setLineWidth(1.8)
                cg.strokePath()
            }

            cg.addPath(seamPath)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.76 * seamAlpha).cgColor)
            cg.setLineWidth(0.85)
            cg.strokePath()

            let jPos = CGPoint(x: wPt.x + t.dx * w, y: wPt.y + t.dy * w)
            let jNeg = CGPoint(x: wPt.x - t.dx * w, y: wPt.y - t.dy * w)
            for corner in [jNeg, jPos] {
                let rx = corner.x - c.x
                let ry = corner.y - c.y
                let rLen = max(hypot(rx, ry), 1.0)
                let align = max(0.0, (rx / rLen) * (-0.56) + (ry / rLen) * 0.80)
                drawHotspot(at: corner, radius: 2.2, intensity: (0.20 + 0.16 * align) * seamAlpha, in: cg)
            }
        }

        cg.restoreGState()
    }

    // MARK: Unified Bubble-to-Bubble Plateau Septum & Meniscus Bridges

    private func drawPairMeniscus(_ pair: PairMeniscusGeometry, in cg: CGContext) {
        let rawStrength = min(max(pair.strength, 0), 1)
        guard rawStrength > 0.02 else { return }

        let s = Self.smoothstep(0, 1, rawStrength)
        let contactBlend = min(max(pair.contactBlend, 0), 1)

        let cA = toStage(pair.centerA)
        let cB = toStage(pair.centerB)
        let mid = toStage(pair.midpoint)
        let n = pair.normal
        let t = pair.tangent
        let w = pair.chordHalfWidth
        let isOverlapping = pair.gap <= 0.01 && w > 0.5 && contactBlend > 0.01

        // Never draw floating white glue across empty air
        if !isOverlapping && pair.gap >= 4.5 {
            return
        }

        let colorA = BubbleColor.isClear(pair.colorHexA)
            ? NSColor(srgbRed: 0.76, green: 0.90, blue: 1.0, alpha: 1.0)
            : BubbleColor.nsColor(pair.colorHexA)
        let colorB = BubbleColor.isClear(pair.colorHexB)
            ? NSColor(srgbRed: 0.84, green: 0.94, blue: 1.0, alpha: 1.0)
            : BubbleColor.nsColor(pair.colorHexB)
        let blendColor = colorA.blended(withFraction: 0.5, of: colorB) ?? colorA

        let angleA = atan2(n.dy, n.dx)
        let angleB = atan2(-n.dy, -n.dx)

        let distA = max((mid.x - cA.x) * n.dx + (mid.y - cA.y) * n.dy, 0.001)
        let distB = max((cB.x - mid.x) * n.dx + (cB.y - mid.y) * n.dy, 0.001)
        let baseThetaA: CGFloat = isOverlapping ? atan2(w, distA) : 0
        let baseThetaB: CGFloat = isOverlapping ? atan2(w, distB) : 0

        let thetaA = min(baseThetaA + pair.filletArc, .pi * 0.44)
        let thetaB = min(baseThetaB + pair.filletArc, .pi * 0.44)

        let cosA = cos(thetaA)
        let sinA = sin(thetaA)
        let cosB = cos(thetaB)
        let sinB = sin(thetaB)

        let aPos = CGPoint(
            x: cA.x + (n.dx * cosA + t.dx * sinA) * pair.radiusA,
            y: cA.y + (n.dy * cosA + t.dy * sinA) * pair.radiusA
        )
        let aNeg = CGPoint(
            x: cA.x + (n.dx * cosA - t.dx * sinA) * pair.radiusA,
            y: cA.y + (n.dy * cosA - t.dy * sinA) * pair.radiusA
        )
        let bPos = CGPoint(
            x: cB.x + (-n.dx * cosB + t.dx * sinB) * pair.radiusB,
            y: cB.y + (-n.dy * cosB + t.dy * sinB) * pair.radiusB
        )
        let bNeg = CGPoint(
            x: cB.x + (-n.dx * cosB - t.dx * sinB) * pair.radiusB,
            y: cB.y + (-n.dy * cosB - t.dy * sinB) * pair.radiusB
        )

        // Exact C1 circle tangent vectors facing across the junction
        let tanAPos = CGVector(dx: n.dx * sinA - t.dx * cosA, dy: n.dy * sinA - t.dy * cosA)
        let tanANeg = CGVector(dx: n.dx * sinA + t.dx * cosA, dy: n.dy * sinA + t.dy * cosA)
        let tanBPos = CGVector(dx: n.dx * sinB + t.dx * cosB, dy: n.dy * sinB + t.dy * cosB)
        let tanBNeg = CGVector(dx: n.dx * sinB - t.dx * cosB, dy: n.dy * sinB - t.dy * cosB)

        let chordSpan = hypot(bPos.x - aPos.x, bPos.y - aPos.y)
        let nominalH = max(chordSpan * 0.42, 1.5)
        let hAAlong = pair.radiusA * sinA
        let hBAlong = pair.radiusB * sinB
        let waistFloor: CGFloat = isOverlapping
            ? w * 0.85
            : max(1.4, min(hAAlong, hBAlong) * 0.30)

        let maxHA = max(1.0, (hAAlong - waistFloor) / max(cosA, 0.25))
        let maxHB = max(1.0, (hBAlong - waistFloor) / max(cosB, 0.25))
        let hA = min(nominalH, maxHA)
        let hB = min(nominalH, maxHB)

        let c1Pos = CGPoint(x: aPos.x + tanAPos.dx * hA, y: aPos.y + tanAPos.dy * hA)
        let c2Pos = CGPoint(x: bPos.x - tanBPos.dx * hB, y: bPos.y - tanBPos.dy * hB)
        let c1Neg = CGPoint(x: aNeg.x + tanANeg.dx * hA, y: aNeg.y + tanANeg.dy * hA)
        let c2Neg = CGPoint(x: bNeg.x - tanBNeg.dx * hB, y: bNeg.y - tanBNeg.dy * hB)

        let glassAlphaScale: CGFloat = reduceTransparency ? 0.55 : 1.0
        let kissFade: CGFloat = isOverlapping ? 1.0 : pow(max(0, 1.0 - pair.gap / 4.5), 2.0) * 0.42

        if isOverlapping {
            let jPos = CGPoint(x: mid.x + t.dx * w, y: mid.y + t.dy * w)
            let jNeg = CGPoint(x: mid.x - t.dx * w, y: mid.y - t.dy * w)
            let sagCtrl = CGPoint(
                x: mid.x + n.dx * (pair.laplaceSag * 2.0),
                y: mid.y + n.dy * (pair.laplaceSag * 2.0)
            )

            // 1. Delicate concave Plateau border pockets at both triple junctions
            let pocketPos = CGMutablePath()
            pocketPos.move(to: aPos)
            pocketPos.addCurve(to: bPos, control1: c1Pos, control2: c2Pos)
            pocketPos.addArc(
                center: cB,
                radius: pair.radiusB,
                startAngle: angleB - thetaB,
                endAngle: angleB - baseThetaB,
                clockwise: false
            )
            pocketPos.addArc(
                center: cA,
                radius: pair.radiusA,
                startAngle: angleA + baseThetaA,
                endAngle: angleA + thetaA,
                clockwise: false
            )
            pocketPos.closeSubpath()

            let pocketNeg = CGMutablePath()
            pocketNeg.move(to: aNeg)
            pocketNeg.addCurve(to: bNeg, control1: c1Neg, control2: c2Neg)
            pocketNeg.addArc(
                center: cB,
                radius: pair.radiusB,
                startAngle: angleB + thetaB,
                endAngle: angleB + baseThetaB,
                clockwise: true
            )
            pocketNeg.addArc(
                center: cA,
                radius: pair.radiusA,
                startAngle: angleA - baseThetaA,
                endAngle: angleA - thetaA,
                clockwise: true
            )
            pocketNeg.closeSubpath()

            let pocketColors = [
                NSColor.white.withAlphaComponent(0.16 * s * glassAlphaScale).cgColor,
                blendColor.withAlphaComponent(0.10 * s * glassAlphaScale).cgColor,
                NSColor.clear.cgColor
            ] as CFArray

            for (pocket, jPt) in [(pocketPos, jPos), (pocketNeg, jNeg)] {
                cg.saveGState()
                cg.addPath(pocket)
                cg.clip()
                if let grad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: pocketColors,
                    locations: [0.0, 0.5, 1.0]
                ) {
                    let spread = max(hypot(bPos.x - aPos.x, bPos.y - aPos.y) * 0.9, 6.0)
                    cg.drawRadialGradient(
                        grad,
                        startCenter: jPt,
                        startRadius: 0,
                        endCenter: jPt,
                        endRadius: spread,
                        options: [.drawsAfterEndLocation]
                    )
                }
                cg.restoreGState()
            }

            // 2. Subtle inward glass-fold Fresnel shading on both sides of the shared septum
            let septumAlpha = contactBlend * s
            let foldDepth: CGFloat = 4.5
            let circleA = CGPath(
                ellipseIn: CGRect(x: cA.x - pair.radiusA, y: cA.y - pair.radiusA, width: pair.radiusA * 2.0, height: pair.radiusA * 2.0),
                transform: nil
            )
            let circleB = CGPath(
                ellipseIn: CGRect(x: cB.x - pair.radiusB, y: cB.y - pair.radiusB, width: pair.radiusB * 2.0, height: pair.radiusB * 2.0),
                transform: nil
            )

            for (circlePath, sign, tint) in [(circleA, CGFloat(-1.0), colorA), (circleB, CGFloat(1.0), colorB)] {
                let foldBand = CGMutablePath()
                foldBand.move(to: jNeg)
                foldBand.addQuadCurve(to: jPos, control: sagCtrl)
                foldBand.addLine(to: CGPoint(x: jPos.x + n.dx * sign * foldDepth, y: jPos.y + n.dy * sign * foldDepth))
                foldBand.addQuadCurve(
                    to: CGPoint(x: jNeg.x + n.dx * sign * foldDepth, y: jNeg.y + n.dy * sign * foldDepth),
                    control: CGPoint(x: sagCtrl.x + n.dx * sign * foldDepth, y: sagCtrl.y + n.dy * sign * foldDepth)
                )
                foldBand.closeSubpath()

                cg.saveGState()
                cg.addPath(circlePath)
                cg.clip()
                cg.addPath(foldBand)
                cg.clip()
                if let foldGrad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        tint.withAlphaComponent(0.10 * septumAlpha * glassAlphaScale).cgColor,
                        NSColor.white.withAlphaComponent(0.05 * septumAlpha * glassAlphaScale).cgColor,
                        NSColor.clear.cgColor
                    ] as CFArray,
                    locations: [0.0, 0.45, 1.0]
                ) {
                    cg.drawLinearGradient(
                        foldGrad,
                        start: mid,
                        end: CGPoint(x: mid.x + n.dx * sign * foldDepth, y: mid.y + n.dy * sign * foldDepth),
                        options: []
                    )
                }
                cg.restoreGState()
            }
        } else {
            let bridge = CGMutablePath()
            bridge.move(to: aPos)
            bridge.addCurve(to: bPos, control1: c1Pos, control2: c2Pos)
            bridge.addArc(
                center: cB,
                radius: pair.radiusB,
                startAngle: angleB - thetaB,
                endAngle: angleB + thetaB,
                clockwise: false
            )
            bridge.addCurve(to: aNeg, control1: c2Neg, control2: c1Neg)
            bridge.addArc(
                center: cA,
                radius: pair.radiusA,
                startAngle: angleA - thetaA,
                endAngle: angleA + thetaA,
                clockwise: false
            )
            bridge.closeSubpath()

            cg.saveGState()
            cg.addPath(bridge)
            cg.clip()
            if let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    NSColor.white.withAlphaComponent(0.14 * s * kissFade * glassAlphaScale).cgColor,
                    blendColor.withAlphaComponent(0.08 * s * kissFade * glassAlphaScale).cgColor,
                    NSColor.clear.cgColor
                ] as CFArray,
                locations: [0.0, 0.55, 1.0]
            ) {
                let spread = max(hypot(bPos.x - aNeg.x, bPos.y - aNeg.y) * 0.65, 8.0)
                cg.drawRadialGradient(
                    grad,
                    startCenter: mid,
                    startRadius: 0,
                    endCenter: mid,
                    endRadius: spread,
                    options: [.drawsAfterEndLocation]
                )
            }
            cg.restoreGState()
        }

        // 3. Outer concave Plateau border rims
        let meniscusRims = CGMutablePath()
        meniscusRims.move(to: aPos)
        meniscusRims.addCurve(to: bPos, control1: c1Pos, control2: c2Pos)
        meniscusRims.move(to: aNeg)
        meniscusRims.addCurve(to: bNeg, control1: c1Neg, control2: c2Neg)

        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        let rimAlpha = s * kissFade
        cg.addPath(meniscusRims)
        cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.12 * rimAlpha).cgColor)
        cg.setLineWidth(1.2)
        cg.strokePath()

        cg.addPath(meniscusRims)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.62 * rimAlpha).cgColor)
        cg.setLineWidth(0.85)
        cg.strokePath()

        // 4. Gossamer Laplace-curved shared septum & lighting-modulated triple-junction catch-lights
        let septumAlpha = contactBlend * s
        if isOverlapping && septumAlpha > 0.01 {
            let jPos = CGPoint(x: mid.x + t.dx * w, y: mid.y + t.dy * w)
            let jNeg = CGPoint(x: mid.x - t.dx * w, y: mid.y - t.dy * w)
            let sagCtrl = CGPoint(
                x: mid.x + n.dx * (pair.laplaceSag * 2.0),
                y: mid.y + n.dy * (pair.laplaceSag * 2.0)
            )

            let septumPath = CGMutablePath()
            septumPath.move(to: jNeg)
            septumPath.addQuadCurve(to: jPos, control: sagCtrl)

            // Fine dark refractive TIR hairline
            cg.addPath(septumPath)
            cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.14 * septumAlpha).cgColor)
            cg.setLineWidth(0.75)
            cg.strokePath()

            // Delicate thin-film spectral iridescence gradient along the shared soap film
            if !reduceTransparency {
                cg.saveGState()
                cg.setLineWidth(2.0)
                cg.setLineCap(.round)
                cg.addPath(septumPath)
                cg.replacePathWithStrokedPath()
                cg.clip()
                if let iridGrad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        NSColor(srgbRed: 0.68, green: 0.92, blue: 1.00, alpha: 0.24 * septumAlpha).cgColor,
                        NSColor(srgbRed: 0.96, green: 0.97, blue: 1.00, alpha: 0.20 * septumAlpha).cgColor,
                        NSColor(srgbRed: 0.95, green: 0.78, blue: 0.98, alpha: 0.24 * septumAlpha).cgColor,
                        NSColor(srgbRed: 0.72, green: 0.93, blue: 1.00, alpha: 0.22 * septumAlpha).cgColor
                    ] as CFArray,
                    locations: [0.0, 0.34, 0.68, 1.0]
                ) {
                    cg.drawLinearGradient(iridGrad, start: jNeg, end: jPos, options: [])
                }
                cg.restoreGState()
            }

            // Crisp specular soap-film highlight
            cg.addPath(septumPath)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.76 * septumAlpha).cgColor)
            cg.setLineWidth(0.85)
            cg.strokePath()

            for cusp in [jNeg, jPos] {
                let rx = cusp.x - mid.x
                let ry = cusp.y - mid.y
                let rLen = max(hypot(rx, ry), 1.0)
                let align = max(0.0, (rx / rLen) * (-0.56) + (ry / rLen) * 0.80)
                drawHotspot(at: cusp, radius: 2.4, intensity: (0.22 + 0.18 * align) * septumAlpha, in: cg)
            }
        }

        cg.restoreGState()
    }

    private func drawHotspot(at pt: CGPoint, radius: CGFloat, intensity: CGFloat, in cg: CGContext) {
        guard intensity > 0.005, let grad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                NSColor.white.withAlphaComponent(intensity).cgColor,
                NSColor(srgbRed: 0.80, green: 0.92, blue: 1.0, alpha: intensity * 0.40).cgColor,
                NSColor.clear.cgColor
            ] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) else { return }
        cg.drawRadialGradient(
            grad,
            startCenter: pt,
            startRadius: 0,
            endCenter: pt,
            endRadius: radius,
            options: []
        )
    }

    // MARK: Pop Burst Droplets & Expanding Film Rupture Ring

    private func drawPopBurst(_ burst: BubblePopBurst, in cg: CGContext) {
        let p = burst.progress
        let alpha = max(0, 1.0 - p)
        guard alpha > 0.01 else { return }

        let center = toStage(burst.center)
        let tintNS = BubbleColor.isClear(burst.colorHex)
            ? NSColor(srgbRed: 0.85, green: 0.94, blue: 1.0, alpha: 1.0)
            : BubbleColor.nsColor(burst.colorHex)

        cg.saveGState()

        // Expanding soap-film rupture ring with faint iridescent halo
        let ringRadius = burst.radius * (0.96 + 0.48 * p)
        let ringRect = CGRect(
            x: center.x - ringRadius,
            y: center.y - ringRadius,
            width: ringRadius * 2.0,
            height: ringRadius * 2.0
        )
        cg.setStrokeColor(tintNS.withAlphaComponent(0.32 * alpha * alpha).cgColor)
        cg.setLineWidth(max(1.2, 4.0 * (1.0 - p)))
        cg.strokeEllipse(in: ringRect)

        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.86 * alpha * alpha).cgColor)
        cg.setLineWidth(max(0.6, 2.0 * (1.0 - p)))
        cg.strokeEllipse(in: ringRect)

        // Initial puncture flash
        if p < 0.35 {
            let flashAlpha = CGFloat(1.0 - p / 0.35) * 0.55
            drawHotspot(at: center, radius: burst.radius * (0.45 + 0.5 * p), intensity: flashAlpha, in: cg)
        }

        // Flying crystal-glass droplets with dark refractive rim, caustic bounce, and pinprick glint
        for drop in burst.droplets {
            let dp = toStage(drop.position)
            let r = drop.radius
            guard r > 0.25 else { continue }
            let rect = CGRect(x: dp.x - r, y: dp.y - r, width: r * 2.0, height: r * 2.0)

            cg.setFillColor(tintNS.withAlphaComponent(0.42 * alpha).cgColor)
            cg.fillEllipse(in: rect)

            cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.18 * alpha).cgColor)
            cg.setLineWidth(1.1)
            cg.strokeEllipse(in: rect)

            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.90 * alpha).cgColor)
            cg.setLineWidth(0.70)
            cg.strokeEllipse(in: rect)

            // Subtle lower-right caustic bounce inside droplet
            let bounceR = max(0.5, r * 0.36)
            let bounceRect = CGRect(
                x: dp.x + r * 0.30 - bounceR,
                y: dp.y - r * 0.32 - bounceR,
                width: bounceR * 2.0,
                height: bounceR * 2.0
            )
            cg.setFillColor(NSColor.white.withAlphaComponent(0.48 * alpha).cgColor)
            cg.fillEllipse(in: bounceRect)

            // Tiny bright specular glint on upper-left of each droplet
            let specR = max(0.45, r * 0.28)
            let specRect = CGRect(
                x: dp.x - r * 0.38 - specR,
                y: dp.y + r * 0.38 - specR,
                width: specR * 2.0,
                height: specR * 2.0
            )
            cg.setFillColor(NSColor.white.withAlphaComponent(0.96 * alpha).cgColor)
            cg.fillEllipse(in: specRect)
        }

        cg.restoreGState()
    }
}

// MARK: - Persistent Top-Left Wooden Stick Overlay

/// Pre-renders a 3x-supersampled cylindrical 3D turned-walnut & whittled-maple stick sprite
/// with wrapping wood grain, scalloped knife-whittled collar, brushed-brass inlay band,
/// carved grip grooves, satin oiled-wood specular sheen, and burnished tip.
private enum WoodenStickArtCache {
    static let spriteRect = CGRect(x: -48.0, y: -8.0, width: 106.0, height: 16.0)
    static let supersample: Int = 3
    static let image: CGImage? = renderStickSprite()

    private static func profileRadius(at x: Float) -> Float? {
        let buttEnd: Float = -43.2
        let pommelR: Float = 4.4
        let pommelCenter: Float = buttEnd + pommelR // -38.8
        let shoulderX: Float = 31.68
        let shoulderR: Float = 3.55
        let tipEnd: Float = 52.8
        let tipR: Float = 0.42

        if x < buttEnd || x > tipEnd { return nil }

        if x < pommelCenter {
            let dx = x - pommelCenter
            let rSq = pommelR * pommelR - dx * dx
            return rSq > 0 ? sqrt(rSq) : nil
        }

        if x <= shoulderX {
            let t = (x - pommelCenter) / (shoulderX - pommelCenter)
            // Gentle palm swell + micro-groove indentations
            var r = pommelR + (shoulderR - pommelR) * t + 0.24 * sin(t * Float.pi)
            let g1 = exp(-pow((x + 33.2) / 0.34, 2.0)) * 0.22
            let g2 = exp(-pow((x + 23.6) / 0.34, 2.0)) * 0.22
            r -= (g1 + g2)
            return r
        }

        let tipCapCenter = tipEnd - tipR
        if x <= tipCapCenter {
            let u = (x - shoulderX) / (tipCapCenter - shoulderX)
            return shoulderR + (tipR - shoulderR) * u
        }

        let dx = x - tipCapCenter
        let rSq = tipR * tipR - dx * dx
        return rSq > 0 ? sqrt(rSq) : nil
    }

    private static func renderStickSprite() -> CGImage? {
        let scale = Float(supersample)
        let w = Int(spriteRect.width) * supersample   // 318
        let h = Int(spriteRect.height) * supersample  // 48
        var bytes = [UInt8](repeating: 0, count: w * h * 4)

        let minX = Float(spriteRect.minX)
        let maxY = Float(spriteRect.maxY)
        let invScale = 1.0 / scale
        let pixelAA: Float = 0.72 * invScale

        // Studio upper-right key light (consistent with desktop bubble lighting)
        let lx: Float = 0.16, ly: Float = 0.78, lz: Float = 0.605
        let hx: Float = lx, hy: Float = ly, hz: Float = lz + 1.0
        let hLen = sqrt(hx * hx + hy * hy + hz * hz)
        let hnx = hx / hLen, hny = hy / hLen, hnz = hz / hLen

        @inline(__always)
        func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
            let span = e1 - e0
            if abs(span) < 1e-6 { return x >= e1 ? 1.0 : 0.0 }
            let t = min(max((x - e0) / span, 0.0), 1.0)
            return t * t * (3.0 - 2.0 * t)
        }

        @inline(__always)
        func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
            a + (b - a) * min(max(t, 0.0), 1.0)
        }

        for py in 0..<h {
            // CGImage row 0 draws at spriteRect.maxY (+y up in AppKit)
            let y = maxY - (Float(py) + 0.5) * invScale
            let rowBase = py * w * 4

            for px in 0..<w {
                let x = minX + (Float(px) + 0.5) * invScale
                guard let r = profileRadius(at: x), r > 0.05 else { continue }
                let absY = abs(y)
                if absY >= r + pixelAA { continue }

                let aa = smoothstep(r + pixelAA, r - pixelAA, absY)
                if aa <= 0.001 { continue }

                let nyLocal = min(max(y / r, -1.0), 1.0)
                let nzRaw = sqrt(max(0.0, 1.0 - nyLocal * nyLocal))

                // Approximate axial slope dr/dx for true 3D conical & grooved shading
                let eps: Float = 0.12
                let rPlus = profileRadius(at: x + eps) ?? 0.0
                let rMinus = profileRadius(at: x - eps) ?? 0.0
                let drdx = (rPlus - rMinus) / (2.0 * eps)
                let nxRaw = -drdx * 0.65

                let nLen = max(sqrt(nxRaw * nxRaw + nyLocal * nyLocal + nzRaw * nzRaw), 1e-5)
                let nx = nxRaw / nLen
                let ny = nyLocal / nLen
                let nz = nzRaw / nLen

                let theta = asin(nyLocal) // -pi/2 ... +pi/2

                // Scalloped knife-whittled boundary between walnut shaft & pale maple tip
                let scallopX: Float = 31.68 + 2.0 * sin(theta * 3.0 + 0.35) + 0.55 * cos(theta * 5.0)
                let tipMask = smoothstep(scallopX - 0.35, scallopX + 0.35, x)

                // Brushed brass inlay collar near butt (-30.6 ... -26.2)
                let brassIn = smoothstep(-30.75, -30.45, x) * (1.0 - smoothstep(-26.35, -26.05, x))
                let brassEdgeAO = (exp(-pow((x + 30.6) / 0.24, 2.0)) + exp(-pow((x + 26.2) / 0.24, 2.0))) * 0.42

                // Carved grip V-grooves AO
                let grooveAO = (exp(-pow((x + 33.2) / 0.36, 2.0)) + exp(-pow((x + 23.6) / 0.36, 2.0))) * 0.48
                let collarStepAO = exp(-pow((x - (scallopX - 0.55)) / 0.55, 2.0)) * 0.26 * (1.0 - tipMask)

                // 1. Walnut wood grain
                let grainWarp = 0.85 * sin(x * 0.068 + theta * 1.4) + 0.35 * cos(x * 0.14 - theta * 2.0)
                let ringWave = sin((theta * 2.7 + grainWarp) * 2.2) * 0.5 + 0.5
                let poreWave = sin(x * 0.44 + theta * 11.5 + grainWarp * 2.8) * 0.5 + 0.5
                let woodTone = min(max(ringWave * 0.78 + poreWave * 0.22, 0.0), 1.0)

                let walnutR = mix(0.24, 0.68, woodTone)
                let walnutG = mix(0.12, 0.43, woodTone)
                let walnutB = mix(0.05, 0.20, woodTone)

                // 2. Freshly whittled maple tip + burnished hardened point
                let tipFiber = sin(theta * 9.5 + x * 0.16) * 0.5 + 0.5
                var tipR = mix(0.86, 0.97, tipFiber)
                var tipG = mix(0.74, 0.90, tipFiber)
                var tipB = mix(0.55, 0.77, tipFiber)
                let pointBurnish = smoothstep(48.6, 52.4, x)
                tipR = mix(tipR, 0.24, pointBurnish)
                tipG = mix(tipG, 0.16, pointBurnish)
                tipB = mix(tipB, 0.11, pointBurnish)

                var baseR = mix(walnutR, tipR, tipMask)
                var baseG = mix(walnutG, tipG, tipMask)
                var baseB = mix(walnutB, tipB, tipMask)

                // 3. Brushed champagne-brass collar
                if brassIn > 0.001 {
                    let brush = sin(theta * 30.0) * 0.035 + sin(x * 8.0) * 0.015
                    let bR = min(max(0.87 + brush, 0.0), 1.0)
                    let bG = min(max(0.73 + brush * 0.85, 0.0), 1.0)
                    let bB = min(max(0.45 + brush * 0.6, 0.0), 1.0)
                    baseR = mix(baseR, bR, brassIn)
                    baseG = mix(baseG, bG, brassIn)
                    baseB = mix(baseB, bB, brassIn)
                }

                // 4. Studio lighting: Lambertian diffuse + warm underside bounce + satin specular
                let ndotl = max(0.0, nx * lx + ny * ly + nz * lz)
                let bounce = max(0.0, -ny) * 0.16
                let ao = max(0.35, 1.0 - grooveAO - brassEdgeAO - collarStepAO)
                let diffuse = (0.34 + 0.74 * ndotl + bounce) * ao

                let ndoth = max(0.0, nx * hnx + ny * hny + nz * hnz)
                let woodSpec = pow(ndoth, 18.0) * mix(0.24, 0.12, tipMask) * ao
                let brassSpec = pow(ndoth, 42.0) * 0.62 * brassIn
                let spec = woodSpec + brassSpec

                // Subtle rim Fresnel kiss on upper & lower silhouette
                let rimLight = pow(1.0 - nz, 3.0) * (ny > 0 ? 0.16 : 0.06)

                let litR = min(max(baseR * diffuse + spec + rimLight, 0.0), 1.0)
                let litG = min(max(baseG * diffuse + spec * 0.96 + rimLight * 0.95, 0.0), 1.0)
                let litB = min(max(baseB * diffuse + spec * 0.88 + rimLight * 0.85, 0.0), 1.0)

                let outA = min(max(aa, 0.0), 1.0)
                let idx = rowBase + px * 4
                bytes[idx] = UInt8((litR * outA * 255.0 + 0.5).rounded(.down))
                bytes[idx + 1] = UInt8((litG * outA * 255.0 + 0.5).rounded(.down))
                bytes[idx + 2] = UInt8((litB * outA * 255.0 + 0.5).rounded(.down))
                bytes[idx + 3] = UInt8((outA * 255.0 + 0.5).rounded(.down))
            }
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: w,
            height: h,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

/// Renders the handcrafted wooden stick resting in the top-left corner, its hold-charge
/// progress ring, manual trajectory guide, aerodynamic flight streaks, and turned wood grain.
final class WoodenStickOverlayView: NSView {
    var isStickEnabled: Bool = true
    var stick: WoodenStickModel = WoodenStickModel()
    var stageOrigin: CGPoint = .zero
    var isHovered: Bool = false
    var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var targetRadius: CGFloat?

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

    private func toStage(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: pt.x - stageOrigin.x, y: pt.y - stageOrigin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isStickEnabled,
              let cg = NSGraphicsContext.current?.cgContext,
              stick.opacity > 0.01 else { return }

        let stickPos = toStage(stick.position)

        // 1. Subtle fading manual trajectory guide while charging & armed (or manual aiming)
        if stick.isCharging && (stick.isArmed || stick.hasManualAim) {
            drawAimGuide(from: toStage(stick.tipPosition), in: cg)
        }

        // 2. Refined circular charge ring around stick anchor
        if stick.isCharging {
            drawChargeRing(around: stickPos, in: cg)
        }

        // 3. Flight motion streaks
        if case .flying = stick.phase, stick.trailPoints.count >= 2 {
            drawFlightTrail(in: cg)
        }

        // 4. Handcrafted 3D turned-walnut & maple wooden stick body
        drawWoodenStick(at: stickPos, in: cg)
    }

    private func drawAimGuide(from tip: CGPoint, in cg: CGContext) {
        let dir = CGVector(dx: cos(stick.angle), dy: sin(stick.angle))
        let totalLength: CGFloat = 290.0
        let stepSpacing: CGFloat = 14.0
        let dashLength: CGFloat = 6.0
        let baseAlpha: CGFloat = stick.isArmed ? 0.74 : 0.44

        cg.saveGState()
        cg.setLineCap(.round)

        var dist: CGFloat = 8.0
        while dist < totalLength {
            let t = dist / totalLength
            let fade = pow(1.0 - t, 1.35)
            let p0 = CGPoint(x: tip.x + dir.dx * dist, y: tip.y + dir.dy * dist)
            let p1 = CGPoint(x: tip.x + dir.dx * (dist + dashLength), y: tip.y + dir.dy * (dist + dashLength))

            // Subtle dark contrast backing for light wallpapers
            cg.move(to: p0)
            cg.addLine(to: p1)
            cg.setStrokeColor(NSColor.black.withAlphaComponent(0.18 * baseAlpha * fade).cgColor)
            cg.setLineWidth(2.4)
            cg.strokePath()

            // Crisp warm-champagne / luminous-white guide dash
            let coreColor = stick.isArmed
                ? NSColor(srgbRed: 1.0, green: 0.86, blue: 0.56, alpha: baseAlpha * fade)
                : NSColor.white.withAlphaComponent(baseAlpha * fade)
            cg.move(to: p0)
            cg.addLine(to: p1)
            cg.setStrokeColor(coreColor.cgColor)
            cg.setLineWidth(1.3)
            cg.strokePath()

            dist += stepSpacing
        }

        cg.restoreGState()
    }

    private func drawChargeRing(around center: CGPoint, in cg: CGContext) {
        let ringR: CGFloat = 22.0
        let trackRect = CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2.0, height: ringR * 2.0)

        cg.saveGState()
        cg.setLineCap(.round)

        // Contrast hairline backing + translucent glass track
        cg.setStrokeColor(NSColor.black.withAlphaComponent(0.16).cgColor)
        cg.setLineWidth(2.8)
        cg.strokeEllipse(in: trackRect)

        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
        cg.setLineWidth(1.6)
        cg.strokeEllipse(in: trackRect)

        // Progress arc from top clockwise
        let startAngle: CGFloat = .pi * 0.5
        let endAngle = startAngle - stick.charge * 2.0 * .pi
        if stick.charge > 0.005 {
            if stick.isArmed {
                cg.addArc(center: center, radius: ringR, startAngle: startAngle, endAngle: endAngle, clockwise: true)
                cg.setStrokeColor(NSColor(srgbRed: 1.0, green: 0.82, blue: 0.42, alpha: 0.28).cgColor)
                cg.setLineWidth(4.8)
                cg.strokePath()
            }
            let arcColor = stick.isArmed
                ? NSColor(srgbRed: 1.0, green: 0.84, blue: 0.46, alpha: 0.96)
                : NSColor.white.withAlphaComponent(0.90)
            cg.addArc(center: center, radius: ringR, startAngle: startAngle, endAngle: endAngle, clockwise: true)
            cg.setStrokeColor(arcColor.cgColor)
            cg.setLineWidth(2.2)
            cg.strokePath()
        }

        cg.restoreGState()
    }

    private func drawFlightTrail(in cg: CGContext) {
        let pts = stick.trailPoints.map(toStage)
        guard pts.count >= 2 else { return }

        cg.saveGState()
        cg.setLineCap(.round)
        for idx in 1..<pts.count {
            let frac = CGFloat(idx) / CGFloat(pts.count - 1)
            cg.move(to: pts[idx - 1])
            cg.addLine(to: pts[idx])
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.32 * frac).cgColor)
            cg.setLineWidth(1.0 + 2.2 * frac)
            cg.strokePath()
        }
        cg.restoreGState()
    }

    private func drawWoodenStick(at center: CGPoint, in cg: CGContext) {
        let len = WoodenStickModel.length
        let buttX = -len * 0.45
        let shoulderX = len * 0.33
        let tipX = len * 0.55

        let buttR: CGFloat = 4.4
        let shoulderR: CGFloat = 3.55
        let tipR: CGFloat = 0.42

        // Subtle armed micro-tremor for tactile tension
        var tremor = CGPoint.zero
        if stick.isCharging && stick.isArmed && !reduceMotion {
            let phase = CACurrentMediaTime() * 52.0
            let amp = 0.75 + 0.85 * stick.charge
            tremor = CGPoint(x: CGFloat(sin(phase)) * amp, y: CGFloat(cos(phase * 1.3)) * amp)
        }

        let hoverScale: CGFloat = (isHovered && stick.phase == .idle) ? 1.06 : 1.0
        let lifted = isHovered || stick.isCharging || stick.phase == .flying

        cg.saveGState()
        cg.setAlpha(stick.opacity)
        cg.translateBy(x: center.x + tremor.x, y: center.y + tremor.y)
        cg.rotate(by: stick.angle)
        cg.scaleBy(x: hoverScale, y: hoverScale)

        // Silhouette path used strictly for accurate dual drop shadows
        let shadowPath = CGMutablePath()
        shadowPath.move(to: CGPoint(x: buttX + buttR, y: buttR))
        shadowPath.addLine(to: CGPoint(x: shoulderX, y: shoulderR))
        shadowPath.addLine(to: CGPoint(x: tipX - tipR, y: tipR))
        shadowPath.addArc(
            center: CGPoint(x: tipX - tipR, y: 0),
            radius: tipR,
            startAngle: .pi * 0.5,
            endAngle: -.pi * 0.5,
            clockwise: true
        )
        shadowPath.addLine(to: CGPoint(x: shoulderX, y: -shoulderR))
        shadowPath.addLine(to: CGPoint(x: buttX + buttR, y: -buttR))
        shadowPath.addArc(
            center: CGPoint(x: buttX + buttR, y: 0),
            radius: buttR,
            startAngle: -.pi * 0.5,
            endAngle: .pi * 0.5,
            clockwise: true
        )
        shadowPath.closeSubpath()

        // 1. Two-tier shadow: wide floating ambient shadow + crisp contact occlusion shadow
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: lifted ? -4.2 : -2.6),
            blur: lifted ? 10.0 : 6.5,
            color: NSColor.black.withAlphaComponent(lifted ? 0.30 : 0.24).cgColor
        )
        cg.setFillColor(NSColor.black.cgColor)
        cg.addPath(shadowPath)
        cg.fillPath()
        cg.restoreGState()

        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -1.1),
            blur: 2.2,
            color: NSColor.black.withAlphaComponent(0.18).cgColor
        )
        cg.setFillColor(NSColor.black.cgColor)
        cg.addPath(shadowPath)
        cg.fillPath()
        cg.restoreGState()

        // 2. Crisp 3x-supersampled cylindrical walnut & maple wood sprite
        if let sprite = WoodenStickArtCache.image {
            cg.interpolationQuality = .high
            cg.draw(sprite, in: WoodenStickArtCache.spriteRect)
        }

        cg.restoreGState()
    }
}
