import CoreGraphics
import Foundation

// MARK: - Flattened Bubble Contour & Meniscus Geometry

/// A single planar (or Laplace-curved) flattening boundary in bubble-local coordinates.
struct BubbleClipPlane: Equatable {
    /// Outward unit normal from the bubble center toward the contact wall or neighbor.
    var normal: CGVector
    /// Signed distance from the bubble's visual center to the flattening plane (`< radius` when flattened).
    var distance: CGFloat
    /// Gentle quadratic sag (`> 0` bows outward along `normal`, `< 0` bows inward).
    var laplaceSag: CGFloat
    /// Expected half-width of the flattened contact chord.
    var chordHalfWidth: CGFloat
}

/// Visual layout for a single bubble after applying surface-tension shift, flattening planes, and stretch.
struct BubbleVisualLayout: Equatable {
    let id: String
    let visualCenter: CGPoint
    let radius: CGFloat
    let clipPlanes: [BubbleClipPlane]
    var stretchVector: CGVector = .zero
}

/// Screen-edge meniscus bridge geometry in desktop coordinates (`+y` up).
struct EdgeMeniscusGeometry: Equatable {
    let bubbleID: String
    let edge: BubbleEdge
    let visualCenter: CGPoint
    let radius: CGFloat
    let wallPoint: CGPoint
    let outwardNormal: CGVector
    let tangent: CGVector
    let wallDistance: CGFloat
    let chordHalfWidth: CGFloat
    let strength: CGFloat
    let colorHex: String
    var contactBlend: CGFloat = 0
    var filletArc: CGFloat = 0.22
}

/// Bubble-to-bubble Plateau septum & concave meniscus bridge geometry in desktop coordinates (`+y` up).
struct PairMeniscusGeometry: Equatable {
    let idA: String
    let idB: String
    let centerA: CGPoint
    let radiusA: CGFloat
    let centerB: CGPoint
    let radiusB: CGFloat
    let midpoint: CGPoint
    let normal: CGVector
    let tangent: CGVector
    let chordHalfWidth: CGFloat
    let laplaceSag: CGFloat
    let strength: CGFloat
    let colorHexA: String
    let colorHexB: String
    let gap: CGFloat
    var contactBlend: CGFloat = 0
    var filletArc: CGFloat = 0.22
}

/// Complete per-frame cohesion layout for all active desktop bubbles and meniscus bridges.
struct StageCohesionLayout: Equatable {
    var bubblesByID: [String: BubbleVisualLayout] = [:]
    var edgeMenisci: [EdgeMeniscusGeometry] = []
    var pairMenisci: [PairMeniscusGeometry] = []
}

enum BubbleCohesionGeometry {
    private static let contourSamples: [CGPoint] = {
        let count = 160
        return (0..<count).map { idx in
            let angle = (CGFloat(idx) / CGFloat(count)) * (2.0 * .pi)
            return CGPoint(x: cos(angle), y: sin(angle))
        }
    }()

    private static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let span = edge1 - edge0
        guard abs(span) > 1e-6 else { return x >= edge1 ? 1 : 0 }
        let t = min(max((x - edge0) / span, 0), 1)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func smin(_ a: CGFloat, _ b: CGFloat, k: CGFloat) -> CGFloat {
        guard k > 1e-4 else { return min(a, b) }
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * h * k / 6.0
    }

    /// Computes exact visual centers, per-bubble flattening clip planes, organic stretch vectors,
    /// and continuous Plateau meniscus bridge geometry for all bubbles, screen edges, and neighbor pairs.
    static func computeLayout(
        bodies: [BubbleBody],
        renderCenters: [String: CGPoint] = [:],
        colorsByID: [String: String] = [:],
        visualScalesByID: [String: CGFloat] = [:],
        bounds: CGRect,
        cohesionEnabled: Bool
    ) -> StageCohesionLayout {
        var layout = StageCohesionLayout()
        guard !bodies.isEmpty else { return layout }

        if !cohesionEnabled {
            for body in bodies {
                let center = renderCenters[body.id] ?? body.position
                layout.bubblesByID[body.id] = BubbleVisualLayout(
                    id: body.id,
                    visualCenter: center,
                    radius: body.radius,
                    clipPlanes: [],
                    stretchVector: .zero
                )
            }
            return layout
        }

        let bodyByID = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, $0) })
        let scaleByID: [String: CGFloat] = Dictionary(
            uniqueKeysWithValues: bodies.map { ($0.id, max(visualScalesByID[$0.id] ?? 1.0, 0.5)) }
        )

        struct PendingEdge {
            let edge: BubbleEdge
            let strength: CGFloat
            let wallCoord: CGFloat
            let outwardNormal: CGVector
        }

        struct PendingPair {
            let idA: String
            let idB: String
            let normal: CGVector
            let laplaceSag: CGFloat
            let strength: CGFloat
        }

        var shiftsByID: [String: CGVector] = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, .zero) })
        var stretchByID: [String: CGVector] = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, .zero) })
        var pendingEdgesByID: [String: [PendingEdge]] = [:]
        var pendingPairs: [PendingPair] = []

        // 1. Screen-edge cohesion targets
        for body in bodies {
            let pos = renderCenters[body.id] ?? body.position
            let scale = scaleByID[body.id] ?? 1.0
            let effR = body.radius * scale
            var edges: [BubbleEdge: CGFloat] = body.edgeSquishes
            if let primary = body.adheredEdge, body.squish > (edges[primary] ?? 0) {
                edges[primary] = body.squish
            }

            for (edge, rawStrength) in edges where rawStrength > 0.02 {
                let strength = min(max(rawStrength, 0), 1)
                let s = pow(smoothstep(0, 1, strength), 1.35)
                let inward = edge.inwardNormal
                let outward = CGVector(dx: -inward.dx, dy: -inward.dy)
                let wallCoord: CGFloat
                let gap: CGFloat
                switch edge {
                case .left:
                    wallCoord = bounds.minX
                    gap = pos.x - (bounds.minX + effR)
                case .right:
                    wallCoord = bounds.maxX
                    gap = (bounds.maxX - effR) - pos.x
                case .bottom:
                    wallCoord = bounds.minY
                    gap = pos.y - (bounds.minY + effR)
                case .top:
                    wallCoord = bounds.maxY
                    gap = (bounds.maxY - effR) - pos.y
                }

                let clampedGap = max(0, gap)
                let w = s * 0.58 * effR
                let delta = effR - sqrt(max(0, effR * effR - w * w))
                let contactEase = smoothstep(0, 1, 1.0 - min(clampedGap, 10.0) / 10.0)
                let shiftMag = delta * contactEase
                shiftsByID[body.id, default: .zero].dx += outward.dx * shiftMag
                shiftsByID[body.id, default: .zero].dy += outward.dy * shiftMag

                if clampedGap > 0.4 && clampedGap < 8.0 {
                    let stretchMag = sin(.pi * min(clampedGap / 8.0, 1.0)) * s * 0.020
                    stretchByID[body.id, default: .zero].dx += outward.dx * stretchMag
                    stretchByID[body.id, default: .zero].dy += outward.dy * stretchMag
                }

                pendingEdgesByID[body.id, default: []].append(
                    PendingEdge(
                        edge: edge,
                        strength: strength,
                        wallCoord: wallCoord,
                        outwardNormal: outward
                    )
                )
            }
        }

        // 2. Bubble-to-bubble cohesion pairs (processed deterministically for idA < idB)
        var processedPairs: Set<String> = []
        for bodyA in bodies {
            for contact in bodyA.neighborContacts where contact.strength > 0.02 {
                guard let bodyB = bodyByID[contact.partnerID] else { continue }
                let pairKey = bodyA.id < bodyB.id ? "\(bodyA.id)|\(bodyB.id)" : "\(bodyB.id)|\(bodyA.id)"
                guard !processedPairs.contains(pairKey) else { continue }
                processedPairs.insert(pairKey)

                let (a, b): (BubbleBody, BubbleBody) = bodyA.id < bodyB.id ? (bodyA, bodyB) : (bodyB, bodyA)
                let posA = renderCenters[a.id] ?? a.position
                let posB = renderCenters[b.id] ?? b.position
                let effRA = a.radius * (scaleByID[a.id] ?? 1.0)
                let effRB = b.radius * (scaleByID[b.id] ?? 1.0)

                let dx = posB.x - posA.x
                let dy = posB.y - posA.y
                let dist = hypot(dx, dy)
                let normal: CGVector
                if dist > 1e-4 {
                    normal = CGVector(dx: dx / dist, dy: dy / dist)
                } else {
                    normal = (bodyA.id < bodyB.id)
                        ? contact.normal
                        : CGVector(dx: -contact.normal.dx, dy: -contact.normal.dy)
                }
                let gap = max(0, dist - (effRA + effRB))

                let strengthB = b.neighborContacts.first { $0.partnerID == a.id }?.strength ?? 0
                let strengthA = a.neighborContacts.first { $0.partnerID == b.id }?.strength ?? contact.strength
                let strength = min(max(max(strengthA, strengthB), 0), 1)
                guard strength > 0.02 else { continue }

                let s = pow(smoothstep(0, 1, strength), 1.35)
                let w = s * 0.55 * min(effRA, effRB)
                let deltaA = effRA - sqrt(max(0, effRA * effRA - w * w))
                let deltaB = effRB - sqrt(max(0, effRB * effRB - w * w))
                let contactEase = smoothstep(0, 1, 1.0 - min(gap, 10.0) / 10.0)

                shiftsByID[a.id, default: .zero].dx += normal.dx * deltaA * contactEase
                shiftsByID[a.id, default: .zero].dy += normal.dy * deltaA * contactEase
                shiftsByID[b.id, default: .zero].dx -= normal.dx * deltaB * contactEase
                shiftsByID[b.id, default: .zero].dy -= normal.dy * deltaB * contactEase

                if gap > 0.4 && gap < 8.0 {
                    let stretchMag = sin(.pi * min(gap / 8.0, 1.0)) * s * 0.020
                    stretchByID[a.id, default: .zero].dx += normal.dx * stretchMag
                    stretchByID[a.id, default: .zero].dy += normal.dy * stretchMag
                    stretchByID[b.id, default: .zero].dx -= normal.dx * stretchMag
                    stretchByID[b.id, default: .zero].dy -= normal.dy * stretchMag
                }

                // Exact Young-Laplace sagitta: smaller bubble's higher internal pressure bows the septum into the larger one.
                let rawLaplaceSag = (w * w * (effRB - effRA)) / max(2.0 * effRA * effRB, 1.0)
                let laplaceSag = min(max(rawLaplaceSag, -0.28 * w), 0.28 * w)

                pendingPairs.append(
                    PendingPair(
                        idA: a.id,
                        idB: b.id,
                        normal: normal,
                        laplaceSag: laplaceSag,
                        strength: strength
                    )
                )
            }
        }

        // 3. Finalize visual centers (clamped total shift <= 0.16 * R) & edge clip planes
        var clipPlanesByID: [String: [BubbleClipPlane]] = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, []) })
        var visualCenterByID: [String: CGPoint] = [:]

        for body in bodies {
            let baseCenter = renderCenters[body.id] ?? body.position
            let scale = scaleByID[body.id] ?? 1.0
            let effR = body.radius * scale

            var shift = shiftsByID[body.id] ?? .zero
            let maxShift = effR * 0.22
            let shiftMag = hypot(shift.dx, shift.dy)
            if shiftMag > maxShift, shiftMag > 1e-4 {
                let clampScale = maxShift / shiftMag
                shift.dx *= clampScale
                shift.dy *= clampScale
            }
            let visualCenter = CGPoint(x: baseCenter.x + shift.dx, y: baseCenter.y + shift.dy)
            visualCenterByID[body.id] = visualCenter

            for edgeItem in pendingEdgesByID[body.id] ?? [] {
                let wallPoint: CGPoint
                switch edgeItem.edge {
                case .left, .right:
                    wallPoint = CGPoint(x: edgeItem.wallCoord, y: visualCenter.y)
                case .bottom, .top:
                    wallPoint = CGPoint(x: visualCenter.x, y: edgeItem.wallCoord)
                }

                let wallDistance = (wallPoint.x - visualCenter.x) * edgeItem.outwardNormal.dx
                    + (wallPoint.y - visualCenter.y) * edgeItem.outwardNormal.dy
                let penetration = max(0, effR - wallDistance)
                let contactBlend = smoothstep(0, 1, penetration / 2.8)
                let actualHalfWidth = penetration > 0
                    ? sqrt(max(0, effR * effR - max(0, wallDistance) * max(0, wallDistance)))
                    : 0
                let gapVal = max(0, wallDistance - effR)
                let filletArc = (0.055 + 0.045 * smoothstep(0, 1, edgeItem.strength))
                    * (1.0 - 0.5 * min(gapVal / 12.0, 1.0))

                if penetration > 0.15 {
                    clipPlanesByID[body.id, default: []].append(
                        BubbleClipPlane(
                            normal: edgeItem.outwardNormal,
                            distance: wallDistance / scale,
                            laplaceSag: 0,
                            chordHalfWidth: actualHalfWidth / scale
                        )
                    )
                }

                let tangent = CGVector(dx: -edgeItem.outwardNormal.dy, dy: edgeItem.outwardNormal.dx)
                layout.edgeMenisci.append(
                    EdgeMeniscusGeometry(
                        bubbleID: body.id,
                        edge: edgeItem.edge,
                        visualCenter: visualCenter,
                        radius: effR,
                        wallPoint: wallPoint,
                        outwardNormal: edgeItem.outwardNormal,
                        tangent: tangent,
                        wallDistance: wallDistance,
                        chordHalfWidth: actualHalfWidth,
                        strength: edgeItem.strength,
                        colorHex: colorsByID[body.id] ?? BubbleColor.defaultHex,
                        contactBlend: contactBlend,
                        filletArc: filletArc
                    )
                )
            }
        }

        // 4. Finalize pair clip planes relative to final visual centers using exact radical plane
        for pair in pendingPairs {
            guard let bodyA = bodyByID[pair.idA],
                  let bodyB = bodyByID[pair.idB],
                  let centerA = visualCenterByID[pair.idA],
                  let centerB = visualCenterByID[pair.idB] else { continue }

            let scaleA = scaleByID[pair.idA] ?? 1.0
            let scaleB = scaleByID[pair.idB] ?? 1.0
            let effRA = bodyA.radius * scaleA
            let effRB = bodyB.radius * scaleB

            let dx = centerB.x - centerA.x
            let dy = centerB.y - centerA.y
            let d = hypot(dx, dy)
            let pairNormal = d > 1e-4 ? CGVector(dx: dx / d, dy: dy / d) : pair.normal
            let pairTangent = CGVector(dx: -pairNormal.dy, dy: pairNormal.dx)

            let penetration = max(0, (effRA + effRB) - d)
            let contactBlend = smoothstep(0, 1, penetration / 2.8)

            let distA: CGFloat
            let distB: CGFloat
            let visualMidpoint: CGPoint
            let visualGap: CGFloat
            let effectiveChord: CGFloat

            if penetration > 0.01 && d > 1e-4 {
                // Visual spheres overlap: radical axis ensures both circles share the exact same chord
                let rawDistA = (d * d + effRA * effRA - effRB * effRB) / (2.0 * d)
                distA = min(max(rawDistA, 0.1 * effRA), effRA)
                distB = d - distA
                visualMidpoint = CGPoint(
                    x: centerA.x + pairNormal.dx * distA,
                    y: centerA.y + pairNormal.dy * distA
                )
                visualGap = 0
                effectiveChord = sqrt(max(0, effRA * effRA - distA * distA))
            } else {
                visualGap = max(0, d - (effRA + effRB))
                distA = effRA + visualGap * 0.5
                distB = effRB + visualGap * 0.5
                visualMidpoint = CGPoint(
                    x: centerA.x + pairNormal.dx * distA,
                    y: centerA.y + pairNormal.dy * distA
                )
                effectiveChord = 0
            }

            let filletArc = (0.055 + 0.045 * smoothstep(0, 1, pair.strength))
                * (1.0 - 0.5 * min(visualGap / 12.0, 1.0))

            if effRA - distA > 0.15 {
                clipPlanesByID[pair.idA, default: []].append(
                    BubbleClipPlane(
                        normal: pairNormal,
                        distance: distA / scaleA,
                        laplaceSag: pair.laplaceSag / scaleA,
                        chordHalfWidth: effectiveChord / scaleA
                    )
                )
            }
            if effRB - distB > 0.15 {
                clipPlanesByID[pair.idB, default: []].append(
                    BubbleClipPlane(
                        normal: CGVector(dx: -pairNormal.dx, dy: -pairNormal.dy),
                        distance: distB / scaleB,
                        laplaceSag: -pair.laplaceSag / scaleB,
                        chordHalfWidth: effectiveChord / scaleB
                    )
                )
            }

            layout.pairMenisci.append(
                PairMeniscusGeometry(
                    idA: pair.idA,
                    idB: pair.idB,
                    centerA: centerA,
                    radiusA: effRA,
                    centerB: centerB,
                    radiusB: effRB,
                    midpoint: visualMidpoint,
                    normal: pairNormal,
                    tangent: pairTangent,
                    chordHalfWidth: effectiveChord,
                    laplaceSag: pair.laplaceSag,
                    strength: pair.strength,
                    colorHexA: colorsByID[pair.idA] ?? BubbleColor.defaultHex,
                    colorHexB: colorsByID[pair.idB] ?? BubbleColor.defaultHex,
                    gap: visualGap,
                    contactBlend: contactBlend,
                    filletArc: filletArc
                )
            )
        }

        for body in bodies {
            let vc = visualCenterByID[body.id] ?? (renderCenters[body.id] ?? body.position)
            var stretch = stretchByID[body.id] ?? .zero
            let stretchMag = hypot(stretch.dx, stretch.dy)
            if stretchMag > 0.024, stretchMag > 1e-5 {
                let sScale = 0.024 / stretchMag
                stretch.dx *= sScale
                stretch.dy *= sScale
            }
            layout.bubblesByID[body.id] = BubbleVisualLayout(
                id: body.id,
                visualCenter: vc,
                radius: body.radius,
                clipPlanes: clipPlanesByID[body.id] ?? [],
                stretchVector: stretch
            )
        }

        return layout
    }

    /// Generates a C1-smooth closed contour `CGPath` for a bubble of `radius` centered at `center`,
    /// flattened along all active `clipPlanes` using cubic smooth-minimum corner rounding and closed quadratic spline.
    static func makeBubbleContourPath(
        radius: CGFloat,
        clipPlanes: [BubbleClipPlane],
        center: CGPoint = .zero
    ) -> CGPath {
        let activePlanes = clipPlanes.filter { $0.distance < radius - 0.1 }
        if activePlanes.isEmpty {
            return CGPath(
                ellipseIn: CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2.0,
                    height: radius * 2.0
                ),
                transform: nil
            )
        }

        var points: [CGPoint] = []
        points.reserveCapacity(contourSamples.count)

        for unit in contourSamples {
            let ux = unit.x
            let uy = unit.y
            var rFinal = radius

            for plane in activePlanes {
                let nx = plane.normal.dx
                let ny = plane.normal.dy
                let cosA = ux * nx + uy * ny
                guard cosA > 0.08 else { continue }

                let tx = -ny
                let ty = nx
                let sinA = ux * tx + uy * ty
                let estT = (plane.distance / cosA) * sinA

                let w = max(plane.chordHalfWidth, 1.0)
                let tNorm = min(abs(estT) / w, 1.0)
                let limit = plane.distance + plane.laplaceSag * max(0, 1.0 - tNorm * tNorm)
                let rPlane = limit / cosA

                let depth = max(0, radius - plane.distance)
                let k = min(max(depth * 0.14, 0.45), radius * 0.032)
                rFinal = smin(rFinal, rPlane, k: k)
            }

            rFinal = min(max(rFinal, radius * 0.15), radius)
            points.append(CGPoint(x: center.x + ux * rFinal, y: center.y + uy * rFinal))
        }

        let path = CGMutablePath()
        guard let last = points.last, let first = points.first else { return path }
        let startMid = CGPoint(x: (last.x + first.x) * 0.5, y: (last.y + first.y) * 0.5)
        path.move(to: startMid)

        for i in points.indices {
            let cur = points[i]
            let next = points[(i + 1) % points.count]
            let endMid = CGPoint(x: (cur.x + next.x) * 0.5, y: (cur.y + next.y) * 0.5)
            path.addQuadCurve(to: endMid, control: cur)
        }
        path.closeSubpath()
        return path
    }
}
