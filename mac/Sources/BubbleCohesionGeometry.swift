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

/// Visual layout for a single bubble after applying surface-tension shift and flattening planes.
struct BubbleVisualLayout: Equatable {
    let id: String
    let visualCenter: CGPoint
    let radius: CGFloat
    let clipPlanes: [BubbleClipPlane]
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
}

/// Complete per-frame cohesion layout for all active desktop bubbles and meniscus bridges.
struct StageCohesionLayout: Equatable {
    var bubblesByID: [String: BubbleVisualLayout] = [:]
    var edgeMenisci: [EdgeMeniscusGeometry] = []
    var pairMenisci: [PairMeniscusGeometry] = []
}

enum BubbleCohesionGeometry {
    private static let contourSamples: [CGPoint] = {
        let count = 128
        return (0..<count).map { idx in
            let angle = (CGFloat(idx) / CGFloat(count)) * (2.0 * .pi)
            return CGPoint(x: cos(angle), y: sin(angle))
        }
    }()

    /// Computes exact visual centers, per-bubble flattening clip planes, and Plateau meniscus
    /// bridge geometry for all bubbles, screen edges, and neighbor pairs.
    static func computeLayout(
        bodies: [BubbleBody],
        renderCenters: [String: CGPoint] = [:],
        colorsByID: [String: String] = [:],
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
                    clipPlanes: []
                )
            }
            return layout
        }

        let bodyByID = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, $0) })

        struct PendingEdge {
            let edge: BubbleEdge
            let strength: CGFloat
            let wallCoord: CGFloat
            let outwardNormal: CGVector
            let gap: CGFloat
            let chordHalfWidth: CGFloat
        }

        struct PendingPair {
            let idA: String
            let idB: String
            let midpoint: CGPoint
            let normal: CGVector
            let tangent: CGVector
            let chordHalfWidth: CGFloat
            let laplaceSag: CGFloat
            let strength: CGFloat
            let gap: CGFloat
        }

        var shiftsByID: [String: CGVector] = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, .zero) })
        var pendingEdgesByID: [String: [PendingEdge]] = [:]
        var pendingPairs: [PendingPair] = []

        // 1. Screen-edge cohesion targets
        for body in bodies {
            let pos = renderCenters[body.id] ?? body.position
            let r = body.radius
            var edges: [BubbleEdge: CGFloat] = body.edgeSquishes
            if let primary = body.adheredEdge, body.squish > (edges[primary] ?? 0) {
                edges[primary] = body.squish
            }

            for (edge, rawStrength) in edges where rawStrength > 0.02 {
                let strength = min(max(rawStrength, 0), 1)
                let inward = edge.inwardNormal
                let outward = CGVector(dx: -inward.dx, dy: -inward.dy)
                let wallCoord: CGFloat
                let gap: CGFloat
                switch edge {
                case .left:
                    wallCoord = bounds.minX
                    gap = pos.x - (bounds.minX + r)
                case .right:
                    wallCoord = bounds.maxX
                    gap = (bounds.maxX - r) - pos.x
                case .bottom:
                    wallCoord = bounds.minY
                    gap = pos.y - (bounds.minY + r)
                case .top:
                    wallCoord = bounds.maxY
                    gap = (bounds.maxY - r) - pos.y
                }

                let w = strength * 0.48 * r
                let delta = r - sqrt(max(0, r * r - w * w))
                let flushFactor = min(max(1.0 - max(0, gap) / 6.0, 0), 1)
                let shiftMag = delta * flushFactor
                shiftsByID[body.id, default: .zero].dx += outward.dx * shiftMag
                shiftsByID[body.id, default: .zero].dy += outward.dy * shiftMag

                pendingEdgesByID[body.id, default: []].append(
                    PendingEdge(
                        edge: edge,
                        strength: strength,
                        wallCoord: wallCoord,
                        outwardNormal: outward,
                        gap: max(0, gap),
                        chordHalfWidth: w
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
                let rA = a.radius
                let rB = b.radius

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
                let tangent = CGVector(dx: -normal.dy, dy: normal.dx)
                let gap = max(0, dist - (rA + rB))

                let strengthB = b.neighborContacts.first { $0.partnerID == a.id }?.strength ?? 0
                let strengthA = a.neighborContacts.first { $0.partnerID == b.id }?.strength ?? contact.strength
                let strength = min(max(max(strengthA, strengthB), 0), 1)
                guard strength > 0.02 else { continue }

                let w = strength * 0.46 * min(rA, rB)
                let deltaA = rA - sqrt(max(0, rA * rA - w * w))
                let deltaB = rB - sqrt(max(0, rB * rB - w * w))
                let flushFactor = min(max(1.0 - gap / 6.0, 0), 1)

                shiftsByID[a.id, default: .zero].dx += normal.dx * deltaA * flushFactor
                shiftsByID[a.id, default: .zero].dy += normal.dy * deltaA * flushFactor
                shiftsByID[b.id, default: .zero].dx -= normal.dx * deltaB * flushFactor
                shiftsByID[b.id, default: .zero].dy -= normal.dy * deltaB * flushFactor

                let midpoint = CGPoint(
                    x: posA.x + normal.dx * (rA + gap * 0.5),
                    y: posA.y + normal.dy * (rA + gap * 0.5)
                )
                let radiusRatio = min(max((rB - rA) / max(rA + rB, 1.0), -0.35), 0.35)
                let laplaceSag = radiusRatio * 0.22 * w

                pendingPairs.append(
                    PendingPair(
                        idA: a.id,
                        idB: b.id,
                        midpoint: midpoint,
                        normal: normal,
                        tangent: tangent,
                        chordHalfWidth: w,
                        laplaceSag: laplaceSag,
                        strength: strength,
                        gap: gap
                    )
                )
            }
        }

        // 3. Finalize visual centers (clamped total shift <= 0.16 * R) & edge clip planes
        var clipPlanesByID: [String: [BubbleClipPlane]] = Dictionary(uniqueKeysWithValues: bodies.map { ($0.id, []) })
        var visualCenterByID: [String: CGPoint] = [:]

        for body in bodies {
            let baseCenter = renderCenters[body.id] ?? body.position
            var shift = shiftsByID[body.id] ?? .zero
            let maxShift = body.radius * 0.16
            let shiftMag = hypot(shift.dx, shift.dy)
            if shiftMag > maxShift, shiftMag > 1e-4 {
                let scale = maxShift / shiftMag
                shift.dx *= scale
                shift.dy *= scale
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

                let actualHalfWidth: CGFloat
                if wallDistance < body.radius - 0.25 {
                    let clampedDist = max(0, wallDistance)
                    actualHalfWidth = sqrt(max(0, body.radius * body.radius - clampedDist * clampedDist))
                    clipPlanesByID[body.id, default: []].append(
                        BubbleClipPlane(
                            normal: edgeItem.outwardNormal,
                            distance: wallDistance,
                            laplaceSag: 0,
                            chordHalfWidth: actualHalfWidth
                        )
                    )
                } else {
                    actualHalfWidth = edgeItem.chordHalfWidth * 0.55
                }

                let tangent = CGVector(dx: -edgeItem.outwardNormal.dy, dy: edgeItem.outwardNormal.dx)
                layout.edgeMenisci.append(
                    EdgeMeniscusGeometry(
                        bubbleID: body.id,
                        edge: edgeItem.edge,
                        visualCenter: visualCenter,
                        radius: body.radius,
                        wallPoint: wallPoint,
                        outwardNormal: edgeItem.outwardNormal,
                        tangent: tangent,
                        wallDistance: wallDistance,
                        chordHalfWidth: actualHalfWidth,
                        strength: edgeItem.strength,
                        colorHex: colorsByID[body.id] ?? BubbleColor.defaultHex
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

            let rA = bodyA.radius
            let rB = bodyB.radius
            let dx = centerB.x - centerA.x
            let dy = centerB.y - centerA.y
            let d = hypot(dx, dy)
            let pairNormal = d > 1e-4 ? CGVector(dx: dx / d, dy: dy / d) : pair.normal
            let pairTangent = CGVector(dx: -pairNormal.dy, dy: pairNormal.dx)

            let distA: CGFloat
            let distB: CGFloat
            let visualMidpoint: CGPoint
            let visualGap: CGFloat
            let effectiveChord: CGFloat

            if d < rA + rB - 0.25 && d > 1e-4 {
                // Visual spheres overlap: radical axis ensures both circles share the exact same chord
                let rawDistA = (d * d + rA * rA - rB * rB) / (2.0 * d)
                distA = min(max(rawDistA, 0.1 * rA), rA - 0.25)
                distB = d - distA
                visualMidpoint = CGPoint(
                    x: centerA.x + pairNormal.dx * distA,
                    y: centerA.y + pairNormal.dy * distA
                )
                visualGap = 0
                effectiveChord = sqrt(max(0, rA * rA - distA * distA))
            } else {
                visualGap = max(0, d - (rA + rB))
                distA = rA + visualGap * 0.5
                distB = rB + visualGap * 0.5
                visualMidpoint = CGPoint(
                    x: centerA.x + pairNormal.dx * distA,
                    y: centerA.y + pairNormal.dy * distA
                )
                effectiveChord = pair.chordHalfWidth * 0.55
            }

            if distA < rA - 0.25 {
                clipPlanesByID[pair.idA, default: []].append(
                    BubbleClipPlane(
                        normal: pairNormal,
                        distance: distA,
                        laplaceSag: pair.laplaceSag,
                        chordHalfWidth: effectiveChord
                    )
                )
            }
            if distB < rB - 0.25 {
                clipPlanesByID[pair.idB, default: []].append(
                    BubbleClipPlane(
                        normal: CGVector(dx: -pairNormal.dx, dy: -pairNormal.dy),
                        distance: distB,
                        laplaceSag: -pair.laplaceSag,
                        chordHalfWidth: effectiveChord
                    )
                )
            }

            layout.pairMenisci.append(
                PairMeniscusGeometry(
                    idA: pair.idA,
                    idB: pair.idB,
                    centerA: centerA,
                    radiusA: rA,
                    centerB: centerB,
                    radiusB: rB,
                    midpoint: visualMidpoint,
                    normal: pairNormal,
                    tangent: pairTangent,
                    chordHalfWidth: effectiveChord,
                    laplaceSag: pair.laplaceSag,
                    strength: pair.strength,
                    colorHexA: colorsByID[pair.idA] ?? BubbleColor.defaultHex,
                    colorHexB: colorsByID[pair.idB] ?? BubbleColor.defaultHex,
                    gap: visualGap
                )
            )
        }

        for body in bodies {
            let vc = visualCenterByID[body.id] ?? (renderCenters[body.id] ?? body.position)
            layout.bubblesByID[body.id] = BubbleVisualLayout(
                id: body.id,
                visualCenter: vc,
                radius: body.radius,
                clipPlanes: clipPlanesByID[body.id] ?? []
            )
        }

        return layout
    }

    /// Generates a closed contour `CGPath` for a bubble of `radius` centered at `center`,
    /// flattened along all active `clipPlanes` (with optional Laplace curvature).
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

        let path = CGMutablePath()
        for (idx, unit) in contourSamples.enumerated() {
            var px = unit.x * radius
            var py = unit.y * radius

            for plane in activePlanes {
                let nx = plane.normal.dx
                let ny = plane.normal.dy
                let tx = -ny
                let ty = nx

                let projN = px * nx + py * ny
                let projT = px * tx + py * ty
                let w = max(plane.chordHalfWidth, 1.0)
                let tNorm = min(abs(projT) / w, 1.0)
                let limit = plane.distance + plane.laplaceSag * max(0, 1.0 - tNorm * tNorm)

                if projN > limit {
                    let excess = projN - limit
                    px -= nx * excess
                    py -= ny * excess
                }
            }

            let pt = CGPoint(x: center.x + px, y: center.y + py)
            if idx == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}
