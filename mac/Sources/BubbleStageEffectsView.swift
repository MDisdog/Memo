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

        let baseAngle = atan2(n.dy, n.dx)
        let w = edge.chordHalfWidth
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

        let gapOut = max(0, edge.wallDistance - r)
        let flare = min(max(r * 0.24, 10.0), 28.0)
            * (0.35 + 0.65 * s)
            * (1.0 - 0.35 * min(gapOut / 30.0, 1.0))
        let wallHalfSpan = w + flare
        let fPos = CGPoint(x: wPt.x + t.dx * wallHalfSpan, y: wPt.y + t.dy * wallHalfSpan)
        let fNeg = CGPoint(x: wPt.x - t.dx * wallHalfSpan, y: wPt.y - t.dy * wallHalfSpan)

        // Exact C1 circle tangent vectors pointing toward the wall
        let tanAPos = CGVector(dx: n.dx * sinT - t.dx * cosT, dy: n.dy * sinT - t.dy * cosT)
        let tanANeg = CGVector(dx: n.dx * sinT + t.dx * cosT, dy: n.dy * sinT + t.dy * cosT)

        let dWallA = max(edge.wallDistance - r * cosT, 1.5)
        let span = hypot(fPos.x - aPos.x, fPos.y - aPos.y)
        let waistFloor = w > 0.5 ? w * 0.72 : max(2.2, r * 0.10 * s)
        let maxHForWall = dWallA * 0.78 / max(sinT, 0.15)
        let maxHForWaist = max(1.5, (r * sinT - waistFloor) / max(cosT, 0.22))
        let h1 = min(span * 0.44, min(maxHForWall, maxHForWaist))
        let h2 = min(span * 0.46, max(flare * 0.72, 4.0))

        let c1Pos = CGPoint(x: aPos.x + tanAPos.dx * h1, y: aPos.y + tanAPos.dy * h1)
        let c2Pos = CGPoint(x: fPos.x - t.dx * h2, y: fPos.y - t.dy * h2)
        let c1Neg = CGPoint(x: aNeg.x + tanANeg.dx * h1, y: aNeg.y + tanANeg.dy * h1)
        let c2Neg = CGPoint(x: fNeg.x + t.dx * h2, y: fNeg.y + t.dy * h2)

        // 1. Exterior liquid meniscus fill (bounded strictly by bubble perimeter so interior stays crystal clear)
        let glassAlphaScale: CGFloat = reduceTransparency ? 0.55 : 1.0
        let fillColors = [
            NSColor.white.withAlphaComponent(0.24 * s * glassAlphaScale).cgColor,
            tintNS.withAlphaComponent(0.14 * s * glassAlphaScale).cgColor,
            NSColor.clear.cgColor
        ] as CFArray

        if contactBlend > 0.01 && w > 0.25 {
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

            for (pocket, centerPt) in [(pocketPos, jPos), (pocketNeg, jNeg)] {
                cg.saveGState()
                cg.addPath(pocket)
                cg.clip()
                if let grad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: fillColors,
                    locations: [0.0, 0.48, 1.0]
                ) {
                    cg.drawRadialGradient(
                        grad,
                        startCenter: centerPt,
                        startRadius: 0,
                        endCenter: centerPt,
                        endRadius: max(flare * 1.1, 14.0),
                        options: [.drawsAfterEndLocation]
                    )
                }
                cg.restoreGState()
            }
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
                colors: fillColors,
                locations: [0.0, 0.55, 1.0]
            ) {
                cg.drawRadialGradient(
                    grad,
                    startCenter: wPt,
                    startRadius: 0,
                    endCenter: wPt,
                    endRadius: max(wallHalfSpan, gapOut + 14.0),
                    options: [.drawsAfterEndLocation]
                )
            }
            cg.restoreGState()
        }

        // 2. Concave meniscus specular rims with subtle refraction shadow
        let meniscusCurves = CGMutablePath()
        meniscusCurves.move(to: aPos)
        meniscusCurves.addCurve(to: fPos, control1: c1Pos, control2: c2Pos)
        meniscusCurves.move(to: aNeg)
        meniscusCurves.addCurve(to: fNeg, control1: c1Neg, control2: c2Neg)

        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        // Subtle dark micro-refraction backing so glass stays crisp on bright wallpapers
        cg.addPath(meniscusCurves)
        cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.09 * s).cgColor)
        cg.setLineWidth(2.2)
        cg.strokePath()

        // Delicate soap-film iridescent bloom
        let iridEdgeColor = BubbleColor.isClear(edge.colorHex)
            ? NSColor(srgbRed: 0.72, green: 0.90, blue: 1.0, alpha: (reduceTransparency ? 0.14 : 0.24) * s)
            : tintNS.withAlphaComponent((reduceTransparency ? 0.14 : 0.22) * s)
        cg.addPath(meniscusCurves)
        cg.setStrokeColor(iridEdgeColor.cgColor)
        cg.setLineWidth(4.0)
        cg.strokePath()

        // Crisp specular rim highlight
        cg.addPath(meniscusCurves)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.76 * s).cgColor)
        cg.setLineWidth(1.15)
        cg.strokePath()

        // 3. Smoothly faded wall contact filament & corner glints
        let seamAlpha = contactBlend * s
        if seamAlpha > 0.01 {
            let seamHalf = w + flare * 0.42
            let seamPath = CGMutablePath()
            seamPath.move(to: CGPoint(x: wPt.x - t.dx * seamHalf, y: wPt.y - t.dy * seamHalf))
            seamPath.addLine(to: CGPoint(x: wPt.x + t.dx * seamHalf, y: wPt.y + t.dy * seamHalf))

            cg.addPath(seamPath)
            cg.setStrokeColor(tintNS.withAlphaComponent(0.22 * seamAlpha).cgColor)
            cg.setLineWidth(3.6)
            cg.strokePath()

            cg.addPath(seamPath)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.84 * seamAlpha).cgColor)
            cg.setLineWidth(1.2)
            cg.strokePath()

            let jPos = CGPoint(x: wPt.x + t.dx * w, y: wPt.y + t.dy * w)
            let jNeg = CGPoint(x: wPt.x - t.dx * w, y: wPt.y - t.dy * w)
            for corner in [jNeg, jPos] {
                drawHotspot(at: corner, radius: 5.0, intensity: 0.50 * seamAlpha, in: cg)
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
        let isOverlapping = pair.gap <= 0.01 && w > 0.5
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

        // Exact C1 circle tangent vectors facing across the gap
        let tanAPos = CGVector(dx: n.dx * sinA - t.dx * cosA, dy: n.dy * sinA - t.dy * cosA)
        let tanANeg = CGVector(dx: n.dx * sinA + t.dx * cosA, dy: n.dy * sinA + t.dy * cosA)
        let tanBPos = CGVector(dx: n.dx * sinB + t.dx * cosB, dy: n.dy * sinB + t.dy * cosB)
        let tanBNeg = CGVector(dx: n.dx * sinB - t.dx * cosB, dy: n.dy * sinB - t.dy * cosB)

        let chordSpan = hypot(bPos.x - aPos.x, bPos.y - aPos.y)
        let nominalH = max(chordSpan * 0.44, 2.5)
        let hAAlong = pair.radiusA * sinA
        let hBAlong = pair.radiusB * sinB
        let waistFloor: CGFloat = isOverlapping
            ? w * 0.72
            : max(2.0, min(hAAlong, hBAlong) * (0.36 - 0.18 * min(pair.gap / 26.0, 1.0)))

        let maxHA = max(1.5, (hAAlong - waistFloor) / max(cosA, 0.25))
        let maxHB = max(1.5, (hBAlong - waistFloor) / max(cosB, 0.25))
        let hA = min(nominalH, maxHA)
        let hB = min(nominalH, maxHB)

        let c1Pos = CGPoint(x: aPos.x + tanAPos.dx * hA, y: aPos.y + tanAPos.dy * hA)
        let c2Pos = CGPoint(x: bPos.x - tanBPos.dx * hB, y: bPos.y - tanBPos.dy * hB)
        let c1Neg = CGPoint(x: aNeg.x + tanANeg.dx * hA, y: aNeg.y + tanANeg.dy * hA)
        let c2Neg = CGPoint(x: bNeg.x - tanBNeg.dx * hB, y: bNeg.y - tanBNeg.dy * hB)

        let glassAlphaScale: CGFloat = reduceTransparency ? 0.55 : 1.0
        let bridgeColors = [
            NSColor.white.withAlphaComponent(0.28 * s * glassAlphaScale).cgColor,
            blendColor.withAlphaComponent(0.16 * s * glassAlphaScale).cgColor,
            NSColor.clear.cgColor
        ] as CFArray

        // 1. Exterior liquid bridge / pocket fills (never overlapping bubble interiors)
        if isOverlapping {
            let jPos = CGPoint(x: mid.x + t.dx * w, y: mid.y + t.dy * w)
            let jNeg = CGPoint(x: mid.x - t.dx * w, y: mid.y - t.dy * w)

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

            for (pocket, jPt) in [(pocketPos, jPos), (pocketNeg, jNeg)] {
                cg.saveGState()
                cg.addPath(pocket)
                cg.clip()
                if let grad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: bridgeColors,
                    locations: [0.0, 0.5, 1.0]
                ) {
                    let spread = max(hypot(bPos.x - aPos.x, bPos.y - aPos.y) * 0.85, 14.0)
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
                colors: bridgeColors,
                locations: [0.0, 0.55, 1.0]
            ) {
                let spread = max(hypot(bPos.x - aNeg.x, bPos.y - aNeg.y) * 0.65, 16.0)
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

        // 2. Outer concave meniscus rims
        let meniscusRims = CGMutablePath()
        meniscusRims.move(to: aPos)
        meniscusRims.addCurve(to: bPos, control1: c1Pos, control2: c2Pos)
        meniscusRims.move(to: aNeg)
        meniscusRims.addCurve(to: bNeg, control1: c1Neg, control2: c2Neg)

        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        cg.addPath(meniscusRims)
        cg.setStrokeColor(NSColor(srgbRed: 0.04, green: 0.07, blue: 0.14, alpha: 0.09 * s).cgColor)
        cg.setLineWidth(2.2)
        cg.strokePath()

        cg.addPath(meniscusRims)
        cg.setStrokeColor(blendColor.withAlphaComponent((reduceTransparency ? 0.15 : 0.24) * s).cgColor)
        cg.setLineWidth(4.2)
        cg.strokePath()

        cg.addPath(meniscusRims)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.76 * s).cgColor)
        cg.setLineWidth(1.15)
        cg.strokePath()

        // 3. Shared Laplace-curved septum filament & triple-junction glints (smoothly faded by contactBlend)
        let septumAlpha = contactBlend * s
        if septumAlpha > 0.01 && w > 0.5 {
            let jPos = CGPoint(x: mid.x + t.dx * w, y: mid.y + t.dy * w)
            let jNeg = CGPoint(x: mid.x - t.dx * w, y: mid.y - t.dy * w)
            let sagCtrl = CGPoint(
                x: mid.x + n.dx * (pair.laplaceSag * 2.0),
                y: mid.y + n.dy * (pair.laplaceSag * 2.0)
            )

            let septumPath = CGMutablePath()
            septumPath.move(to: jNeg)
            septumPath.addQuadCurve(to: jPos, control: sagCtrl)

            // Delicate iridescent soap-film bloom along shared septum
            cg.addPath(septumPath)
            cg.setStrokeColor(NSColor(srgbRed: 0.92, green: 0.80, blue: 1.0, alpha: 0.16 * septumAlpha).cgColor)
            cg.setLineWidth(4.8)
            cg.strokePath()

            cg.addPath(septumPath)
            cg.setStrokeColor(blendColor.withAlphaComponent((reduceTransparency ? 0.16 : 0.26) * septumAlpha).cgColor)
            cg.setLineWidth(3.4)
            cg.strokePath()

            cg.addPath(septumPath)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.86 * septumAlpha).cgColor)
            cg.setLineWidth(1.2)
            cg.strokePath()

            for cusp in [jNeg, jPos] {
                drawHotspot(at: cusp, radius: 5.5, intensity: 0.54 * septumAlpha, in: cg)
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

/// Renders the handcrafted wooden stick resting in the top-left corner, its hold-charge
/// progress ring, magnetic aim reticle/trajectory, aerodynamic flight streaks, and wood grain.
final class WoodenStickOverlayView: NSView {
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
        guard let cg = NSGraphicsContext.current?.cgContext, stick.opacity > 0.01 else { return }

        let stickPos = toStage(stick.position)

        // 1. Target reticle & aim dotted guide while charging & armed (or manual aiming)
        if stick.isCharging && (stick.isArmed || stick.hasManualAim) {
            drawAimGuide(from: toStage(stick.tipPosition), in: cg)
        }

        // 2. Circular charge ring around stick anchor
        if stick.isCharging {
            drawChargeRing(around: stickPos, in: cg)
        }

        // 3. Flight motion streaks
        if case .flying = stick.phase, stick.trailPoints.count >= 2 {
            drawFlightTrail(in: cg)
        }

        // 4. Handcrafted wooden stick body
        drawWoodenStick(at: stickPos, in: cg)
    }

    private func drawAimGuide(from tip: CGPoint, in cg: CGContext) {
        let guideColor = stick.isArmed
            ? NSColor(srgbRed: 1.0, green: 0.78, blue: 0.34, alpha: 0.85)
            : NSColor.white.withAlphaComponent(0.55)

        cg.saveGState()
        cg.setLineCap(.round)

        if let targetScreenPt = stick.lockedTargetPoint {
            let targetPt = toStage(targetScreenPt)
            let ringR = (targetRadius ?? 48.0) + (stick.isArmed ? 7.0 : 4.0)

            // Dotted guide line from tip to locked bubble perimeter
            cg.setStrokeColor(guideColor.withAlphaComponent(stick.isArmed ? 0.65 : 0.35).cgColor)
            cg.setLineWidth(1.5)
            cg.setLineDash(phase: 0, lengths: [5, 6])
            cg.move(to: tip)
            cg.addLine(to: targetPt)
            cg.strokePath()

            // Target reticle ring
            cg.setLineDash(phase: 0, lengths: [])
            let ringRect = CGRect(
                x: targetPt.x - ringR,
                y: targetPt.y - ringR,
                width: ringR * 2.0,
                height: ringR * 2.0
            )
            cg.setStrokeColor(guideColor.cgColor)
            cg.setLineWidth(stick.isArmed ? 2.0 : 1.2)
            cg.strokeEllipse(in: ringRect)
        } else {
            let endPt = CGPoint(
                x: tip.x + cos(stick.angle) * 260.0,
                y: tip.y + sin(stick.angle) * 260.0
            )
            cg.setStrokeColor(guideColor.withAlphaComponent(0.48).cgColor)
            cg.setLineWidth(1.4)
            cg.setLineDash(phase: 0, lengths: [5, 6])
            cg.move(to: tip)
            cg.addLine(to: endPt)
            cg.strokePath()
        }

        cg.restoreGState()
    }

    private func drawChargeRing(around center: CGPoint, in cg: CGContext) {
        let ringR: CGFloat = 24.0
        cg.saveGState()
        cg.setLineCap(.round)

        // Subtle track
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
        cg.setLineWidth(2.6)
        cg.strokeEllipse(
            in: CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2.0, height: ringR * 2.0)
        )

        // Progress arc from top clockwise
        let startAngle: CGFloat = .pi * 0.5
        let endAngle = startAngle - stick.charge * 2.0 * .pi
        let arcColor = stick.isArmed
            ? NSColor(srgbRed: 1.0, green: 0.76, blue: 0.28, alpha: 0.95)
            : NSColor.white.withAlphaComponent(0.88)

        cg.addArc(center: center, radius: ringR, startAngle: startAngle, endAngle: endAngle, clockwise: true)
        cg.setStrokeColor(arcColor.cgColor)
        cg.setLineWidth(3.0)
        cg.strokePath()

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

        let buttR: CGFloat = 4.3
        let shoulderR: CGFloat = 3.5
        let tipR: CGFloat = 0.55

        // Subtle armed micro-tremor for tactile tension
        var tremor = CGPoint.zero
        if stick.isCharging && stick.isArmed && !reduceMotion {
            let phase = CACurrentMediaTime() * 52.0
            let amp = 0.8 + 0.9 * stick.charge
            tremor = CGPoint(x: CGFloat(sin(phase)) * amp, y: CGFloat(cos(phase * 1.3)) * amp)
        }

        let hoverScale: CGFloat = (isHovered && stick.phase == .idle) ? 1.06 : 1.0

        cg.saveGState()
        cg.setAlpha(stick.opacity)
        cg.translateBy(x: center.x + tremor.x, y: center.y + tremor.y)
        cg.rotate(by: stick.angle)
        cg.scaleBy(x: hoverScale, y: hoverScale)

        // Full stick silhouette path
        let fullPath = CGMutablePath()
        fullPath.move(to: CGPoint(x: buttX + 2.0, y: buttR))
        fullPath.addLine(to: CGPoint(x: shoulderX, y: shoulderR))
        fullPath.addLine(to: CGPoint(x: tipX, y: tipR))
        fullPath.addArc(
            center: CGPoint(x: tipX, y: 0),
            radius: tipR,
            startAngle: .pi * 0.5,
            endAngle: -.pi * 0.5,
            clockwise: true
        )
        fullPath.addLine(to: CGPoint(x: shoulderX, y: -shoulderR))
        fullPath.addLine(to: CGPoint(x: buttX + 2.0, y: -buttR))
        fullPath.addArc(
            center: CGPoint(x: buttX + 2.0, y: 0),
            radius: buttR,
            startAngle: -.pi * 0.5,
            endAngle: .pi * 0.5,
            clockwise: true
        )
        fullPath.closeSubpath()

        // 1. Soft drop shadow
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -2.5),
            blur: isHovered ? 8.0 : 5.0,
            color: NSColor.black.withAlphaComponent(0.32).cgColor
        )
        cg.setFillColor(NSColor(srgbRed: 0.45, green: 0.28, blue: 0.14, alpha: 1.0).cgColor)
        cg.addPath(fullPath)
        cg.fillPath()
        cg.restoreGState()

        // 2. Cylindrical oak/walnut shaft gradient
        cg.saveGState()
        cg.addPath(fullPath)
        cg.clip()

        if let shaftGrad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                NSColor(srgbRed: 0.90, green: 0.71, blue: 0.46, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.72, green: 0.48, blue: 0.25, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.50, green: 0.30, blue: 0.13, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.36, green: 0.20, blue: 0.08, alpha: 1.0).cgColor
            ] as CFArray,
            locations: [0.0, 0.32, 0.72, 1.0]
        ) {
            cg.drawLinearGradient(
                shaftGrad,
                start: CGPoint(x: 0, y: buttR),
                end: CGPoint(x: 0, y: -buttR),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Subtle curved wood-grain streaks
        cg.setStrokeColor(NSColor(srgbRed: 0.28, green: 0.15, blue: 0.06, alpha: 0.35).cgColor)
        cg.setLineWidth(0.75)
        for (yOff, bend) in [(1.4, 0.5), (-0.4, -0.4), (-1.9, 0.3)] as [(CGFloat, CGFloat)] {
            cg.move(to: CGPoint(x: buttX + 4.0, y: yOff))
            cg.addQuadCurve(
                to: CGPoint(x: shoulderX - 2.0, y: yOff * 0.8),
                control: CGPoint(x: 0, y: yOff + bend)
            )
            cg.strokePath()
        }

        // Decorative carved grip bands near butt
        cg.setStrokeColor(NSColor(srgbRed: 0.24, green: 0.13, blue: 0.05, alpha: 0.55).cgColor)
        cg.setLineWidth(1.2)
        for bandX in [buttX + 10.0, buttX + 15.0] {
            cg.move(to: CGPoint(x: bandX, y: buttR))
            cg.addLine(to: CGPoint(x: bandX, y: -buttR))
            cg.strokePath()
        }

        // 3. Freshly whittled pale cream conical tip
        let tipPath = CGMutablePath()
        tipPath.move(to: CGPoint(x: shoulderX, y: shoulderR))
        tipPath.addLine(to: CGPoint(x: tipX + 1.0, y: tipR))
        tipPath.addLine(to: CGPoint(x: tipX + 1.0, y: -tipR))
        tipPath.addLine(to: CGPoint(x: shoulderX, y: -shoulderR))
        tipPath.closeSubpath()

        cg.addPath(tipPath)
        cg.clip()
        if let tipGrad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                NSColor(srgbRed: 0.98, green: 0.92, blue: 0.80, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.88, green: 0.74, blue: 0.52, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.68, green: 0.50, blue: 0.30, alpha: 1.0).cgColor
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            cg.drawLinearGradient(
                tipGrad,
                start: CGPoint(x: 0, y: shoulderR),
                end: CGPoint(x: 0, y: -shoulderR),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        cg.restoreGState()

        // Crisp bevel outline & sharp needle point glint
        cg.addPath(fullPath)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
        cg.setLineWidth(0.6)
        cg.strokePath()

        cg.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        cg.fillEllipse(in: CGRect(x: tipX - 1.1, y: -0.6, width: 1.8, height: 1.8))

        cg.restoreGState()
    }
}
