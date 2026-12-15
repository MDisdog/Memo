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

    // MARK: Screen-Edge Meniscus Drawing

    private func drawEdgeMeniscus(_ edge: EdgeMeniscusGeometry, in cg: CGContext) {
        let strength = min(max(edge.strength, 0), 1)
        guard strength > 0.02 else { return }

        let c = toStage(edge.visualCenter)
        let wPt = toStage(edge.wallPoint)
        let r = edge.radius
        let n = edge.outwardNormal
        let t = edge.tangent
        let tintNS = BubbleColor.isClear(edge.colorHex)
            ? NSColor(srgbRed: 0.78, green: 0.90, blue: 1.0, alpha: 1.0)
            : BubbleColor.nsColor(edge.colorHex)

        if edge.wallDistance < r - 0.25 {
            let w = edge.chordHalfWidth
            let jPos = CGPoint(x: wPt.x + t.dx * w, y: wPt.y + t.dy * w)
            let jNeg = CGPoint(x: wPt.x - t.dx * w, y: wPt.y - t.dy * w)

            let flare = min(max(r * 0.26, 11.0), 32.0) * (0.40 + 0.60 * strength)
            let fPos = CGPoint(x: jPos.x + t.dx * flare, y: jPos.y + t.dy * flare)
            let fNeg = CGPoint(x: jNeg.x - t.dx * flare, y: jNeg.y - t.dy * flare)

            let baseTheta = atan2(w, max(edge.wallDistance, 0.0))
            let arcDelta: CGFloat = min(0.32, 0.14 + 0.16 * strength)
            let thetaA = min(baseTheta + arcDelta, .pi * 0.48)
            let cosA = cos(thetaA)
            let sinA = sin(thetaA)
            let aPos = CGPoint(
                x: c.x + (n.dx * cosA + t.dx * sinA) * r,
                y: c.y + (n.dy * cosA + t.dy * sinA) * r
            )
            let aNeg = CGPoint(
                x: c.x + (n.dx * cosA - t.dx * sinA) * r,
                y: c.y + (n.dy * cosA - t.dy * sinA) * r
            )

            // Meniscus fillet wedge fills
            for (aEnd, jEnd, fEnd) in [(aPos, jPos, fPos), (aNeg, jNeg, fNeg)] {
                let wedge = CGMutablePath()
                wedge.move(to: aEnd)
                wedge.addQuadCurve(to: fEnd, control: jEnd)
                wedge.addLine(to: jEnd)
                wedge.closeSubpath()

                cg.saveGState()
                cg.addPath(wedge)
                cg.clip()
                if let grad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        NSColor.white.withAlphaComponent(0.38 * strength).cgColor,
                        tintNS.withAlphaComponent(0.20 * strength).cgColor,
                        NSColor.clear.cgColor
                    ] as CFArray,
                    locations: [0.0, 0.45, 1.0]
                ) {
                    cg.drawRadialGradient(
                        grad,
                        startCenter: jEnd,
                        startRadius: 0,
                        endCenter: jEnd,
                        endRadius: max(flare, 12.0),
                        options: [.drawsAfterEndLocation]
                    )
                }
                cg.restoreGState()
            }

            // Soft wide caustic glow along wall seam & fillets
            let fullCurve = CGMutablePath()
            fullCurve.move(to: fNeg)
            fullCurve.addQuadCurve(to: aNeg, control: jNeg)
            fullCurve.move(to: jNeg)
            fullCurve.addLine(to: jPos)
            fullCurve.move(to: aPos)
            fullCurve.addQuadCurve(to: fPos, control: jPos)

            cg.saveGState()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.addPath(fullCurve)
            cg.setStrokeColor(tintNS.withAlphaComponent((reduceTransparency ? 0.16 : 0.28) * strength).cgColor)
            cg.setLineWidth(6.5)
            cg.strokePath()

            cg.addPath(fullCurve)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.45 * strength).cgColor)
            cg.setLineWidth(2.8)
            cg.strokePath()

            // Crisp specular wall filament
            let crispSeam = CGMutablePath()
            crispSeam.move(to: CGPoint(x: jNeg.x - t.dx * flare * 0.55, y: jNeg.y - t.dy * flare * 0.55))
            crispSeam.addLine(to: CGPoint(x: jPos.x + t.dx * flare * 0.55, y: jPos.y + t.dy * flare * 0.55))
            cg.addPath(crispSeam)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.88 * strength).cgColor)
            cg.setLineWidth(1.35)
            cg.strokePath()

            // Plateau junction corner hotspots
            for corner in [jNeg, jPos] {
                drawHotspot(at: corner, radius: 7.0 * (0.5 + 0.5 * strength), intensity: 0.72 * strength, in: cg)
            }
            cg.restoreGState()
        } else {
            // Stretching hourglass liquid neck when pulling slightly off the wall
            let bridgeW = max(4.0, edge.chordHalfWidth)
            let wallSpread = bridgeW * 1.18
            let neckSpan = max(edge.wallDistance - r * 0.92, 2.0)
            let bubbleAttach = CGPoint(x: c.x + n.dx * (r * 0.94), y: c.y + n.dy * (r * 0.94))
            let midNeck = CGPoint(x: (bubbleAttach.x + wPt.x) * 0.5, y: (bubbleAttach.y + wPt.y) * 0.5)
            let waist = bridgeW * 0.42

            let aPos = CGPoint(x: bubbleAttach.x + t.dx * bridgeW, y: bubbleAttach.y + t.dy * bridgeW)
            let aNeg = CGPoint(x: bubbleAttach.x - t.dx * bridgeW, y: bubbleAttach.y - t.dy * bridgeW)
            let fPos = CGPoint(x: wPt.x + t.dx * wallSpread, y: wPt.y + t.dy * wallSpread)
            let fNeg = CGPoint(x: wPt.x - t.dx * wallSpread, y: wPt.y - t.dy * wallSpread)
            let ctrlPos = CGPoint(x: midNeck.x + t.dx * waist, y: midNeck.y + t.dy * waist)
            let ctrlNeg = CGPoint(x: midNeck.x - t.dx * waist, y: midNeck.y - t.dy * waist)

            let neckPath = CGMutablePath()
            neckPath.move(to: aPos)
            neckPath.addQuadCurve(to: fPos, control: ctrlPos)
            neckPath.addLine(to: fNeg)
            neckPath.addQuadCurve(to: aNeg, control: ctrlNeg)
            neckPath.closeSubpath()

            cg.saveGState()
            cg.addPath(neckPath)
            cg.setFillColor(tintNS.withAlphaComponent(0.18 * strength).cgColor)
            cg.fillPath()

            let neckEdges = CGMutablePath()
            neckEdges.move(to: aPos)
            neckEdges.addQuadCurve(to: fPos, control: ctrlPos)
            neckEdges.move(to: aNeg)
            neckEdges.addQuadCurve(to: fNeg, control: ctrlNeg)
            cg.addPath(neckEdges)
            cg.setLineCap(.round)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.65 * strength).cgColor)
            cg.setLineWidth(1.25)
            cg.strokePath()
            _ = neckSpan
            cg.restoreGState()
        }
    }

    // MARK: Bubble-to-Bubble Plateau Septum & Meniscus Bridges

    private func drawPairMeniscus(_ pair: PairMeniscusGeometry, in cg: CGContext) {
        let strength = min(max(pair.strength, 0), 1)
        guard strength > 0.02 else { return }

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

        if pair.gap < 3.5 && w > 1.0 {
            let jPos = CGPoint(x: mid.x + t.dx * w, y: mid.y + t.dy * w)
            let jNeg = CGPoint(x: mid.x - t.dx * w, y: mid.y - t.dy * w)
            let sagCtrl = CGPoint(x: mid.x + n.dx * (pair.laplaceSag * 2.0), y: mid.y + n.dy * (pair.laplaceSag * 2.0))

            // Compute smooth perimeter attachment points slightly outside the triple junctions
            let arcDelta = min(0.30, 0.14 + 0.16 * strength)

            let distA = max((mid.x - cA.x) * n.dx + (mid.y - cA.y) * n.dy, 0)
            let thetaA = min(atan2(w, distA) + arcDelta, .pi * 0.48)
            let aPos = CGPoint(
                x: cA.x + (n.dx * cos(thetaA) + t.dx * sin(thetaA)) * pair.radiusA,
                y: cA.y + (n.dy * cos(thetaA) + t.dy * sin(thetaA)) * pair.radiusA
            )
            let aNeg = CGPoint(
                x: cA.x + (n.dx * cos(thetaA) - t.dx * sin(thetaA)) * pair.radiusA,
                y: cA.y + (n.dy * cos(thetaA) - t.dy * sin(thetaA)) * pair.radiusA
            )

            let distB = max((cB.x - mid.x) * n.dx + (cB.y - mid.y) * n.dy, 0)
            let thetaB = min(atan2(w, distB) + arcDelta, .pi * 0.48)
            let bPos = CGPoint(
                x: cB.x + (-n.dx * cos(thetaB) + t.dx * sin(thetaB)) * pair.radiusB,
                y: cB.y + (-n.dy * cos(thetaB) + t.dy * sin(thetaB)) * pair.radiusB
            )
            let bNeg = CGPoint(
                x: cB.x + (-n.dx * cos(thetaB) - t.dx * sin(thetaB)) * pair.radiusB,
                y: cB.y + (-n.dy * cos(thetaB) - t.dy * sin(thetaB)) * pair.radiusB
            )

            let bridgeOffset = max(3.5, min(min(pair.radiusA, pair.radiusB) * 0.10, 10.0)) * strength
            let ctrlPos = CGPoint(x: jPos.x + t.dx * bridgeOffset, y: jPos.y + t.dy * bridgeOffset)
            let ctrlNeg = CGPoint(x: jNeg.x - t.dx * bridgeOffset, y: jNeg.y - t.dy * bridgeOffset)

            // 1. Concave Plateau meniscus bridge pocket fills at both ends
            for (pA, pB, jPt, ctrl) in [(aPos, bPos, jPos, ctrlPos), (aNeg, bNeg, jNeg, ctrlNeg)] {
                let pocket = CGMutablePath()
                pocket.move(to: pA)
                pocket.addQuadCurve(to: pB, control: ctrl)
                pocket.addLine(to: jPt)
                pocket.closeSubpath()

                cg.saveGState()
                cg.addPath(pocket)
                cg.clip()
                if let grad = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        NSColor.white.withAlphaComponent(0.55 * strength).cgColor,
                        blendColor.withAlphaComponent(0.30 * strength).cgColor,
                        NSColor.clear.cgColor
                    ] as CFArray,
                    locations: [0.0, 0.5, 1.0]
                ) {
                    let spread = max(hypot(pB.x - pA.x, pB.y - pA.y) * 0.75, 14.0)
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

            // 2. Soft outer caustic bloom & luminous inner halo across septum + meniscus arms
            let filmGlowPath = CGMutablePath()
            filmGlowPath.move(to: jNeg)
            filmGlowPath.addQuadCurve(to: jPos, control: sagCtrl)
            filmGlowPath.move(to: aPos)
            filmGlowPath.addQuadCurve(to: jPos, control: CGPoint(x: (aPos.x + jPos.x) * 0.5 + t.dx * 1.2, y: (aPos.y + jPos.y) * 0.5 + t.dy * 1.2))
            filmGlowPath.move(to: bPos)
            filmGlowPath.addQuadCurve(to: jPos, control: CGPoint(x: (bPos.x + jPos.x) * 0.5 + t.dx * 1.2, y: (bPos.y + jPos.y) * 0.5 + t.dy * 1.2))
            filmGlowPath.move(to: aNeg)
            filmGlowPath.addQuadCurve(to: jNeg, control: CGPoint(x: (aNeg.x + jNeg.x) * 0.5 - t.dx * 1.2, y: (aNeg.y + jNeg.y) * 0.5 - t.dy * 1.2))
            filmGlowPath.move(to: bNeg)
            filmGlowPath.addQuadCurve(to: jNeg, control: CGPoint(x: (bNeg.x + jNeg.x) * 0.5 - t.dx * 1.2, y: (bNeg.y + jNeg.y) * 0.5 - t.dy * 1.2))

            cg.saveGState()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            // Wide caustic bloom
            cg.addPath(filmGlowPath)
            cg.setStrokeColor(blendColor.withAlphaComponent((reduceTransparency ? 0.18 : 0.34) * strength).cgColor)
            cg.setLineWidth(8.0)
            cg.strokePath()

            // Luminous inner halo
            cg.addPath(filmGlowPath)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.48 * strength).cgColor)
            cg.setLineWidth(3.0)
            cg.strokePath()

            // Concave meniscus outer bridges (continuous arc between A and B)
            let bridgeRim = CGMutablePath()
            bridgeRim.move(to: aPos)
            bridgeRim.addQuadCurve(to: bPos, control: ctrlPos)
            bridgeRim.move(to: aNeg)
            bridgeRim.addQuadCurve(to: bNeg, control: ctrlNeg)
            cg.addPath(bridgeRim)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.76 * strength).cgColor)
            cg.setLineWidth(1.25)
            cg.strokePath()

            // Razor-crisp pure-white shared septum filament
            let septumPath = CGMutablePath()
            septumPath.move(to: jNeg)
            septumPath.addQuadCurve(to: jPos, control: sagCtrl)
            cg.addPath(septumPath)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.96 * strength).cgColor)
            cg.setLineWidth(1.4)
            cg.strokePath()

            // Plateau triple-junction bright cusps
            for cusp in [jNeg, jPos] {
                drawHotspot(at: cusp, radius: 8.5 * (0.55 + 0.45 * strength), intensity: 0.85 * strength, in: cg)
            }
            cg.restoreGState()
        } else {
            // Stretching hourglass liquid bridge when approaching / pulling apart
            let bridgeW = max(5.0, w)
            let attachA = CGPoint(x: cA.x + n.dx * (pair.radiusA * 0.92), y: cA.y + n.dy * (pair.radiusA * 0.92))
            let attachB = CGPoint(x: cB.x - n.dx * (pair.radiusB * 0.92), y: cB.y - n.dy * (pair.radiusB * 0.92))
            let waist = bridgeW * 0.38

            let aPos = CGPoint(x: attachA.x + t.dx * bridgeW, y: attachA.y + t.dy * bridgeW)
            let aNeg = CGPoint(x: attachA.x - t.dx * bridgeW, y: attachA.y - t.dy * bridgeW)
            let bPos = CGPoint(x: attachB.x + t.dx * bridgeW, y: attachB.y + t.dy * bridgeW)
            let bNeg = CGPoint(x: attachB.x - t.dx * bridgeW, y: attachB.y - t.dy * bridgeW)
            let ctrlPos = CGPoint(x: mid.x + t.dx * waist, y: mid.y + t.dy * waist)
            let ctrlNeg = CGPoint(x: mid.x - t.dx * waist, y: mid.y - t.dy * waist)

            let bridge = CGMutablePath()
            bridge.move(to: aPos)
            bridge.addQuadCurve(to: bPos, control: ctrlPos)
            bridge.addLine(to: bNeg)
            bridge.addQuadCurve(to: aNeg, control: ctrlNeg)
            bridge.closeSubpath()

            cg.saveGState()
            cg.addPath(bridge)
            cg.setFillColor(blendColor.withAlphaComponent(0.20 * strength).cgColor)
            cg.fillPath()

            let bridgeEdges = CGMutablePath()
            bridgeEdges.move(to: aPos)
            bridgeEdges.addQuadCurve(to: bPos, control: ctrlPos)
            bridgeEdges.move(to: aNeg)
            bridgeEdges.addQuadCurve(to: bNeg, control: ctrlNeg)
            cg.addPath(bridgeEdges)
            cg.setLineCap(.round)
            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.68 * strength).cgColor)
            cg.setLineWidth(1.25)
            cg.strokePath()
            cg.restoreGState()
        }
    }

    private func drawHotspot(at pt: CGPoint, radius: CGFloat, intensity: CGFloat, in cg: CGContext) {
        guard let grad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                NSColor.white.withAlphaComponent(intensity).cgColor,
                NSColor(srgbRed: 0.80, green: 0.92, blue: 1.0, alpha: intensity * 0.45).cgColor,
                NSColor.clear.cgColor
            ] as CFArray,
            locations: [0.0, 0.42, 1.0]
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

        // Expanding soap-film rupture ring
        let ringRadius = burst.radius * (0.96 + 0.48 * p)
        let ringRect = CGRect(
            x: center.x - ringRadius,
            y: center.y - ringRadius,
            width: ringRadius * 2.0,
            height: ringRadius * 2.0
        )
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.82 * alpha * alpha).cgColor)
        cg.setLineWidth(max(0.6, 2.2 * (1.0 - p)))
        cg.strokeEllipse(in: ringRect)

        // Initial puncture flash
        if p < 0.35 {
            let flashAlpha = CGFloat(1.0 - p / 0.35) * 0.55
            drawHotspot(at: center, radius: burst.radius * (0.45 + 0.5 * p), intensity: flashAlpha, in: cg)
        }

        // Flying glass/liquid droplets
        for drop in burst.droplets {
            let dp = toStage(drop.position)
            let r = drop.radius
            guard r > 0.25 else { continue }
            let rect = CGRect(x: dp.x - r, y: dp.y - r, width: r * 2.0, height: r * 2.0)

            cg.setFillColor(tintNS.withAlphaComponent(0.55 * alpha).cgColor)
            cg.fillEllipse(in: rect)

            cg.setStrokeColor(NSColor.white.withAlphaComponent(0.88 * alpha).cgColor)
            cg.setLineWidth(0.75)
            cg.strokeEllipse(in: rect)

            // Tiny bright specular glint on upper-left of each droplet
            let specR = max(0.5, r * 0.32)
            let specRect = CGRect(
                x: dp.x - r * 0.38 - specR,
                y: dp.y + r * 0.38 - specR,
                width: specR * 2.0,
                height: specR * 2.0
            )
            cg.setFillColor(NSColor.white.withAlphaComponent(0.95 * alpha).cgColor)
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
