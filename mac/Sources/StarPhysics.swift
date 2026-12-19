import CoreGraphics
import Foundation

// MARK: - Star Mode Physics Constants

enum StarPhysicsTuning {
    /// Scaled Newtonian gravitational constant (`pt³ / (mass · s²)`) tuned for calm, readable desktop orbits.
    static let gravitationalConstant: CGFloat = 26_000.0
    /// Plummer softening multiplier relative to sum of radii, preventing singularities on close approach.
    static let softeningFactor: CGFloat = 0.68
    /// Elastic restitution between colliding celestial bodies in pure undamped symplectic mode (`tidal == 0`).
    static let collisionRestitution: CGFloat = 0.78
    /// Soft absorbed restitution between colliding bodies when tidal stabilization is active.
    static let stabilizedCollisionRestitution: CGFloat = 0.25
    /// Elastic restitution against screen boundaries in pure undamped symplectic mode (`tidal == 0`).
    static let wallRestitution: CGFloat = 0.85
    /// Soft absorbed wall restitution when galactic halo & tidal stabilization are active.
    static let dampedWallRestitution: CGFloat = 0.45
    /// Maximum frame delta accepted before clamping, preventing post-sleep spikes.
    static let maxFrameStep: TimeInterval = 1.0 / 30.0
    /// Velocity Verlet substeps per frame for tight symplectic energy conservation.
    static let substeps: Int = 3
    /// Hard safety cap on orbital speed (`pt/s`).
    static let maxSpeed: CGFloat = 1800.0
    /// Maximum flick speed imparted on cursor release (`pt/s`).
    static let maxFlickSpeed: CGFloat = 1100.0
    /// Minimum displacement (`pt`) between consecutive orbital trail samples.
    static let trailSampleDistance: CGFloat = 6.0
}

// MARK: - Isolated Star System Region

/// Defines the spatial territory and identity of one gravitationally isolated star system.
struct StarSystemRegion: Equatable {
    let id: String
    var title: String
    var center: CGPoint
    var radiusX: CGFloat
    var radiusY: CGFloat
    var accentHex: String
}

// MARK: - Celestial Rigid Body

struct StarBody: Equatable {
    let id: String
    var systemID: String
    var position: CGPoint
    var velocity: CGVector = .zero
    var acceleration: CGVector = .zero
    /// Active gravitational simulation mass (scaled hierarchically in stable solar systems).
    var mass: CGFloat
    /// Baseline astrophysical mass before hierarchical primary/satellite mass ratio scaling.
    var rawMass: CGFloat
    /// Assigned circular/elliptical orbital lane radius (`0` for primary/solo body).
    var targetOrbitRadius: CGFloat = 0
    /// True for the dominant central primary star (or multi-star core member) of its system.
    var isPrimary: Bool = false
    /// Slot index (`0..<coreCount`) when part of a symmetric multi-star core (binary/triple/quartet).
    var coreSlotIndex: Int = 0
    /// Number of equal-mass core stars orbiting the system barycenter (`1` = single star).
    var coreCount: Int = 1
    var radius: CGFloat
    var celestialType: CelestialBodyType
    var accentHex: String
    var isDragging: Bool = false
    var isLocked: Bool = false
    var pointerVelocity: CGVector = .zero
    var trail: [CGPoint] = []

    var inverseMass: CGFloat {
        (isDragging || isLocked) ? 0 : 1.0 / max(mass, 0.01)
    }

    var speed: CGFloat {
        hypot(velocity.dx, velocity.dy)
    }

    init(
        id: String,
        systemID: String = StarPhysicsWorld.defaultSystemID,
        position: CGPoint,
        velocity: CGVector = .zero,
        acceleration: CGVector = .zero,
        mass: CGFloat,
        rawMass: CGFloat? = nil,
        targetOrbitRadius: CGFloat = 0,
        isPrimary: Bool = false,
        coreSlotIndex: Int = 0,
        coreCount: Int = 1,
        radius: CGFloat,
        celestialType: CelestialBodyType,
        accentHex: String? = nil,
        isDragging: Bool = false,
        isLocked: Bool = false,
        pointerVelocity: CGVector = .zero,
        trail: [CGPoint] = []
    ) {
        let clampedMass = max(mass, 0.01)
        self.id = id
        self.systemID = systemID
        self.position = position
        self.velocity = velocity
        self.acceleration = acceleration
        self.mass = clampedMass
        self.rawMass = max(rawMass ?? clampedMass, 0.01)
        self.targetOrbitRadius = max(0, targetOrbitRadius)
        self.isPrimary = isPrimary
        self.coreSlotIndex = max(0, coreSlotIndex)
        self.coreCount = max(1, coreCount)
        self.radius = max(radius, 12.0)
        self.celestialType = celestialType
        self.accentHex = accentHex ?? celestialType.accentHex
        self.isDragging = isDragging
        self.isLocked = isLocked
        self.pointerVelocity = pointerVelocity
        self.trail = trail
    }
}

// MARK: - Newtonian N-Body Gravity World (Velocity Verlet + Stability Triad + Multi-System Isolation)

/// Real-world Newtonian N-body gravitational simulation featuring:
/// - Strict inter-system isolation (zero gravity and zero collisions across distinct `systemID`s)
/// - Hierarchical solar-system mass ratios preventing comparable-mass N-body chaos
/// - Soft galactic halo containment preserving angular momentum instead of rigid wall bouncing
/// - Gentle tidal circularization keeping orbits serene and automatically re-stabilizing after drags
struct StarPhysicsWorld {
    static let defaultSystemID = "single-system"

    private(set) var bodies: [StarBody] = []
    private(set) var systems: [StarSystemRegion] = []
    private(set) var pointerSamples: [BubblePhysicsWorld.PointerSample] = []

    init(bodies: [StarBody] = [], systems: [StarSystemRegion] = []) {
        self.bodies = bodies
        self.systems = systems
    }

    // MARK: System & Body Management

    func system(id: String) -> StarSystemRegion? {
        systems.first { $0.id == id }
    }

    mutating func setSystems(_ newSystems: [StarSystemRegion]) {
        systems = newSystems
    }

    func body(id: String) -> StarBody? {
        bodies.first { $0.id == id }
    }

    mutating func upsert(_ body: StarBody) {
        if let idx = bodies.firstIndex(where: { $0.id == body.id }) {
            bodies[idx] = body
        } else {
            bodies.append(body)
        }
    }

    @discardableResult
    mutating func removeBody(id: String) -> Bool {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return false }
        bodies.remove(at: idx)
        return true
    }

    mutating func setLocked(id: String, locked: Bool) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        guard bodies[idx].isLocked != locked else { return }
        bodies[idx].isLocked = locked
        if locked {
            bodies[idx].velocity = .zero
            bodies[idx].acceleration = .zero
        }
    }

    mutating func clearTrails() {
        for idx in bodies.indices {
            bodies[idx].trail.removeAll(keepingCapacity: true)
        }
    }

    // MARK: Whole-System Rigid Dragging

    /// Translates an entire star system (its center, all member bodies, and their trails)
    /// rigidly by `delta` while clamping safely inside `bounds`.
    @discardableResult
    mutating func translateSystem(id systemID: String, delta: CGVector, bounds: CGRect) -> CGVector {
        guard let sIdx = systems.firstIndex(where: { $0.id == systemID }) else { return .zero }
        let region = systems[sIdx]
        let marginX = min(region.radiusX * 0.65, 90.0)
        let marginY = min(region.radiusY * 0.65, 80.0)

        let minX = bounds.minX + marginX
        let maxX = bounds.maxX - marginX
        let minY = bounds.minY + marginY
        let maxY = bounds.maxY - marginY

        let rawX = region.center.x + delta.dx
        let rawY = region.center.y + delta.dy
        let newX = maxX >= minX ? min(max(rawX, minX), maxX) : bounds.midX
        let newY = maxY >= minY ? min(max(rawY, minY), maxY) : bounds.midY

        let applied = CGVector(dx: newX - region.center.x, dy: newY - region.center.y)
        guard abs(applied.dx) > 1e-4 || abs(applied.dy) > 1e-4 else { return .zero }

        systems[sIdx].center = CGPoint(x: newX, y: newY)
        for idx in bodies.indices where bodies[idx].systemID == systemID {
            bodies[idx].position.x += applied.dx
            bodies[idx].position.y += applied.dy
            for tIdx in bodies[idx].trail.indices {
                bodies[idx].trail[tIdx].x += applied.dx
                bodies[idx].trail[tIdx].y += applied.dy
            }
        }
        return applied
    }

    // MARK: Single-Body Drag & Flick Tracking

    mutating func beginDrag(id: String, at point: CGPoint, time: TimeInterval = 0) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        bodies[idx].isDragging = true
        bodies[idx].velocity = .zero
        bodies[idx].acceleration = .zero
        bodies[idx].pointerVelocity = .zero
        bodies[idx].trail.removeAll(keepingCapacity: true)
        pointerSamples = [BubblePhysicsWorld.PointerSample(time: time, position: point)]
    }

    mutating func drag(id: String, to point: CGPoint, time: TimeInterval = 0) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        let prevPos = bodies[idx].position
        pointerSamples.append(BubblePhysicsWorld.PointerSample(time: time, position: point))
        pruneSamples(now: time)

        var measured = BubblePhysicsWorld.computeFlickVelocity(from: pointerSamples, releaseTime: time)
        if measured == .zero, pointerSamples.count >= 2 {
            let lastDt = pointerSamples[pointerSamples.count - 1].time - pointerSamples[pointerSamples.count - 2].time
            if lastDt <= 1e-5 {
                measured = CGVector(dx: (point.x - prevPos.x) * 60.0, dy: (point.y - prevPos.y) * 60.0)
            }
        }
        bodies[idx].position = point
        bodies[idx].pointerVelocity = clampVector(measured, maxMagnitude: StarPhysicsTuning.maxFlickSpeed)
    }

    mutating func endDrag(id: String, time: TimeInterval = 0) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        var releaseVel = BubblePhysicsWorld.computeFlickVelocity(from: pointerSamples, releaseTime: time)
        if releaseVel == .zero,
           let last = pointerSamples.last,
           abs(time - last.time) <= 1e-5 {
            releaseVel = bodies[idx].pointerVelocity
        }
        releaseVel = clampVector(releaseVel, maxMagnitude: StarPhysicsTuning.maxFlickSpeed)
        bodies[idx].isDragging = false
        bodies[idx].velocity = releaseVel
        bodies[idx].pointerVelocity = .zero
        bodies[idx].trail.removeAll(keepingCapacity: true)
        pointerSamples.removeAll(keepingCapacity: true)

        // Adopt a comfortable non-overlapping orbital lane around the system core barycenter after manual release.
        if !bodies[idx].isPrimary {
            let sysID = bodies[idx].systemID
            let primaries = bodies.filter { $0.systemID == sysID && $0.isPrimary && $0.id != id }
            if !primaries.isEmpty {
                var mSum: CGFloat = 0
                var bx: CGFloat = 0
                var by: CGFloat = 0
                for p in primaries {
                    let m = max(p.mass, 0.01)
                    mSum += m
                    bx += m * p.position.x
                    by += m * p.position.y
                }
                let barycenter = mSum > 0 ? CGPoint(x: bx / mSum, y: by / mSum) : primaries[0].position
                let maxCoreReach = primaries.map { hypot($0.position.x - barycenter.x, $0.position.y - barycenter.y) + $0.radius }.max() ?? 0
                let dist = hypot(bodies[idx].position.x - barycenter.x, bodies[idx].position.y - barycenter.y)
                let minSafe = maxCoreReach + bodies[idx].radius + 36.0
                let region = system(id: sysID)
                let maxSafe = region.map { min($0.radiusX, $0.radiusY) * 0.86 } ?? max(dist, minSafe)
                var chosenR = min(max(dist, minSafe), max(minSafe, maxSafe))

                // Cluster existing satellite rings and snap into the nearest ring if radially overlapping.
                let otherSats = bodies.filter { $0.systemID == sysID && !$0.isPrimary && $0.id != id && $0.targetOrbitRadius > 1.0 }
                    .sorted { $0.targetOrbitRadius < $1.targetOrbitRadius }
                var rings: [(radius: CGFloat, maxR: CGFloat)] = []
                for sat in otherSats {
                    if let last = rings.last, abs(sat.targetOrbitRadius - last.radius) <= 24.0 {
                        let newMax = max(last.maxR, sat.radius)
                        let newAvg = (last.radius + sat.targetOrbitRadius) * 0.5
                        rings[rings.count - 1] = (newAvg, newMax)
                    } else {
                        rings.append((sat.targetOrbitRadius, sat.radius))
                    }
                }
                if let snapRing = rings.filter({ abs(chosenR - $0.radius) < (bodies[idx].radius + $0.maxR + 20.0) })
                    .min(by: { abs(chosenR - $0.radius) < abs(chosenR - $1.radius) }) {
                    chosenR = snapRing.radius
                }
                bodies[idx].targetOrbitRadius = chosenR
            }
        }
    }

    private mutating func pruneSamples(now: TimeInterval) {
        let cutoff = now - BubblePhysicsWorld.flickWindow * 2.5
        while pointerSamples.count > 2, let oldest = pointerSamples.first, oldest.time < cutoff {
            pointerSamples.removeFirst()
        }
        if pointerSamples.count > 48 {
            pointerSamples.removeFirst(pointerSamples.count - 48)
        }
    }

    // MARK: Gravitational Accelerations (Strict Inter-System Isolation + Newton's 3rd Law)

    func computeAccelerations(positions: [CGPoint], gravityScale: CGFloat) -> [CGVector] {
        let count = bodies.count
        var acc = Array(repeating: CGVector.zero, count: count)
        guard count > 1 else { return acc }
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0)

        for i in 0..<(count - 1) {
            let bi = bodies[i]
            let pi = positions[i]
            let fixedI = bi.isDragging || bi.isLocked
            for j in (i + 1)..<count {
                let bj = bodies[j]
                // Zero gravitational force between bodies belonging to different star systems.
                if bi.systemID != bj.systemID { continue }

                let pj = positions[j]
                let fixedJ = bj.isDragging || bj.isLocked
                if fixedI && fixedJ { continue }

                let dx = pj.x - pi.x
                let dy = pj.y - pi.y
                let eps = StarPhysicsTuning.softeningFactor * (bi.radius + bj.radius)
                let distSq = dx * dx + dy * dy + eps * eps
                let dist = sqrt(distSq)
                guard dist > 1e-6 else { continue }
                let invDist3 = 1.0 / (distSq * dist)
                let fx = gEff * dx * invDist3
                let fy = gEff * dy * invDist3

                if !fixedI {
                    acc[i].dx += fx * bj.mass
                    acc[i].dy += fy * bj.mass
                }
                if !fixedJ {
                    acc[j].dx -= fx * bi.mass
                    acc[j].dy -= fy * bi.mass
                }
            }
        }
        return acc
    }

    // MARK: Stability Triad (Primary Anchor + Tidal Circularization + Soft Galactic Halo Containment)

    private func applyStabilizationForces(
        into acc: inout [CGVector],
        positions: [CGPoint],
        bounds: CGRect,
        gravityScale: CGFloat,
        tidal: CGFloat
    ) {
        guard tidal > 0.001 else { return }
        let baseAcc = acc
        let cancelAlpha = min(max(tidal, 0.0), 1.0)
        let sqrtTidal = sqrt(max(tidal, 0.0))
        let systemByID = Dictionary(uniqueKeysWithValues: systems.map { ($0.id, $0) })

        // Count members and collect core star(s) per system.
        var memberCounts: [String: Int] = [:]
        var coreIndicesBySystem: [String: [Int]] = [:]
        for idx in bodies.indices {
            let sysID = bodies[idx].systemID
            memberCounts[sysID, default: 0] += 1
            if bodies[idx].isPrimary {
                coreIndicesBySystem[sysID, default: []].append(idx)
            }
        }
        for idx in bodies.indices {
            let sysID = bodies[idx].systemID
            if coreIndicesBySystem[sysID] == nil || coreIndicesBySystem[sysID]!.isEmpty {
                coreIndicesBySystem[sysID] = [idx]
            } else if coreIndicesBySystem[sysID]!.count == 1 && !bodies[coreIndicesBySystem[sysID]![0]].isPrimary {
                let existing = coreIndicesBySystem[sysID]![0]
                if bodies[idx].mass > bodies[existing].mass {
                    coreIndicesBySystem[sysID] = [idx]
                }
            }
        }
        for sysID in coreIndicesBySystem.keys {
            coreIndicesBySystem[sysID]?.sort { bodies[$0].coreSlotIndex < bodies[$1].coreSlotIndex }
        }

        let defaultRegion = StarSystemRegion(
            id: Self.defaultSystemID,
            title: "",
            center: CGPoint(x: bounds.midX, y: bounds.midY),
            radiusX: max(120.0, bounds.width * 0.46),
            radiusY: max(110.0, bounds.height * 0.43),
            accentHex: "#FFFFFF"
        )

        // Precompute barycenter position, velocity, acceleration, total core mass, mean core orbit radius, and symmetric phase for each system.
        struct SystemCoreState {
            var pos: CGPoint
            var vel: CGVector
            var acc: CGVector
            var totalMass: CGFloat
            var avgRadius: CGFloat
            var avgCoreOrbitRadius: CGFloat
            var meanPhase: CGFloat
            var indices: [Int]
        }
        var coreStateBySystem: [String: SystemCoreState] = [:]
        for (sysID, cIndices) in coreIndicesBySystem {
            var mSum: CGFloat = 0
            var pxSum: CGFloat = 0
            var pySum: CGFloat = 0
            var vxSum: CGFloat = 0
            var vySum: CGFloat = 0
            var axSum: CGFloat = 0
            var aySum: CGFloat = 0
            var rSum: CGFloat = 0
            for cIdx in cIndices {
                let m = max(bodies[cIdx].mass, 0.01)
                mSum += m
                pxSum += m * positions[cIdx].x
                pySum += m * positions[cIdx].y
                vxSum += m * bodies[cIdx].velocity.dx
                vySum += m * bodies[cIdx].velocity.dy
                axSum += m * baseAcc[cIdx].dx
                aySum += m * baseAcc[cIdx].dy
                rSum += bodies[cIdx].radius
            }
            let bPos = mSum > 0 ? CGPoint(x: pxSum / mSum, y: pySum / mSum) : defaultRegion.center
            let bVel = mSum > 0 ? CGVector(dx: vxSum / mSum, dy: vySum / mSum) : .zero
            let bAcc = mSum > 0 ? CGVector(dx: axSum / mSum, dy: aySum / mSum) : .zero
            let count = max(1, cIndices.count)
            var coreOrbitRSum: CGFloat = 0
            var phaseCosSum: CGFloat = 0
            var phaseSinSum: CGFloat = 0
            for cIdx in cIndices {
                let dx = positions[cIdx].x - bPos.x
                let dy = positions[cIdx].y - bPos.y
                coreOrbitRSum += hypot(dx, dy)
                let basePhase = atan2(dy, dx) - (2.0 * .pi * CGFloat(bodies[cIdx].coreSlotIndex) / CGFloat(count))
                phaseCosSum += cos(basePhase)
                phaseSinSum += sin(basePhase)
            }
            let avgCoreR = cIndices.count >= 2 ? (coreOrbitRSum / CGFloat(count)) : 0
            let meanPhase = hypot(phaseCosSum, phaseSinSum) > 1e-3
                ? atan2(phaseSinSum, phaseCosSum)
                : atan2(positions[cIndices[0]].y - bPos.y, positions[cIndices[0]].x - bPos.x)
            coreStateBySystem[sysID] = SystemCoreState(
                pos: bPos,
                vel: bVel,
                acc: bAcc,
                totalMass: mSum,
                avgRadius: rSum / CGFloat(count),
                avgCoreOrbitRadius: avgCoreR,
                meanPhase: meanPhase,
                indices: cIndices
            )
        }

        for idx in bodies.indices {
            let body = bodies[idx]
            if body.isDragging || body.isLocked { continue }
            let pos = positions[idx]
            let vel = body.velocity
            let region = systemByID[body.systemID] ?? defaultRegion
            let isSolo = (memberCounts[body.systemID] ?? 1) <= 1

            if let core = coreStateBySystem[body.systemID] {
                let coreCount = core.indices.count

                if coreCount == 1 && core.indices[0] == idx {
                    // 1a. Single-primary anchor keeping central star smoothly near system center.
                    let toCenterX = region.center.x - pos.x
                    let toCenterY = region.center.y - pos.y
                    let kAnchor: CGFloat = isSolo ? 1.8 : 2.4
                    let cAnchor: CGFloat = isSolo ? 2.6 : 3.2
                    acc[idx].dx += kAnchor * toCenterX - cAnchor * vel.dx
                    acc[idx].dy += kAnchor * toCenterY - cAnchor * vel.dy
                } else if coreCount >= 2 && body.isPrimary {
                    // 1b. Multi-star core (binary / Lagrange triangle / symmetric quartet):
                    // barycenter anchor + feedback-linearized radial rail + symmetric phase-symmetry locking.
                    acc[idx].dx += 3.0 * (region.center.x - core.pos.x) - 3.6 * core.vel.dx
                    acc[idx].dy += 3.0 * (region.center.y - core.pos.y) - 3.6 * core.vel.dy

                    let dx = pos.x - core.pos.x
                    let dy = pos.y - core.pos.y
                    let r = max(hypot(dx, dy), 1.0)
                    let rx = dx / r
                    let ry = dy / r
                    let tx = -ry
                    let ty = rx

                    let relVx = vel.dx - core.vel.dx
                    let relVy = vel.dy - core.vel.dy
                    let vr = relVx * rx + relVy * ry
                    let vt = relVx * tx + relVy * ty

                    let relGx = baseAcc[idx].dx - core.acc.dx
                    let relGy = baseAcc[idx].dy - core.acc.dy
                    let gR = relGx * rx + relGy * ry
                    let gT = relGx * tx + relGy * ty

                    let targetR = body.targetOrbitRadius > 1.0 ? body.targetOrbitRadius : r
                    let perStarMass = core.totalMass / CGFloat(coreCount)
                    let vCore = Self.computeRegularPolygonCentripetalSpeed(
                        count: coreCount,
                        coreMass: perStarMass,
                        radius: targetR,
                        bodyRadius: core.avgRadius,
                        gravityScale: gravityScale
                    )

                    let centrifugal = (vt * vt) / max(r, 20.0)
                    let kCoreR = 5.0 * tidal
                    let cCoreR = 2.1 * sqrt(kCoreR)
                    let aRadial = -cancelAlpha * (centrifugal + gR) + min(max(kCoreR * (targetR - r) - cCoreR * vr, -600.0), 600.0)

                    // Maintain exact angular separation (180° binary, 120° Lagrange triple, 90° quartet) symmetrically.
                    let curAngle = atan2(dy, dx)
                    let idealAngle = core.meanPhase + (2.0 * .pi * CGFloat(body.coreSlotIndex) / CGFloat(coreCount))
                    var angleErr = idealAngle - curAngle
                    while angleErr > .pi { angleErr -= 2.0 * .pi }
                    while angleErr <= -.pi { angleErr += 2.0 * .pi }
                    let cCoreT = 3.2 * sqrtTidal
                    let kPhase = 2.4 * tidal
                    let aTang = -cancelAlpha * gT + min(max(cCoreT * (vCore - vt) + kPhase * angleErr * targetR, -500.0), 500.0)

                    acc[idx].dx += aRadial * rx + aTang * tx
                    acc[idx].dy += aRadial * ry + aTang * ty
                } else {
                    // 2. Feedback-linearized critically-damped radial rail & tangential speed matching relative to core barycenter.
                    let dx = pos.x - core.pos.x
                    let dy = pos.y - core.pos.y
                    let r = max(hypot(dx, dy), 1.0)
                    let rx = dx / r
                    let ry = dy / r
                    let tx = -ry
                    let ty = rx

                    let relVx = vel.dx - core.vel.dx
                    let relVy = vel.dy - core.vel.dy
                    let vr = relVx * rx + relVy * ry
                    let vt = relVx * tx + relVy * ty

                    let relGx = baseAcc[idx].dx - core.acc.dx
                    let relGy = baseAcc[idx].dy - core.acc.dy
                    let gR = relGx * rx + relGy * ry
                    let gT = relGx * tx + relGy * ty

                    let targetR = body.targetOrbitRadius > 1.0 ? body.targetOrbitRadius : r
                    let vCirc = Self.computeCircumbinaryCircularSpeed(
                        coreCount: coreCount,
                        coreTotalMass: core.totalMass,
                        coreRadius: coreCount >= 2 ? core.avgCoreOrbitRadius : 0,
                        orbitRadius: targetR,
                        avgCoreRadius: core.avgRadius,
                        bodyRadius: body.radius,
                        gravityScale: gravityScale
                    )

                    let centrifugal = (vt * vt) / max(r, 20.0)
                    let kSatR = 4.0 * tidal
                    let cSatR = 2.1 * sqrt(kSatR)
                    let radialTrack = body.targetOrbitRadius > 1.0 ? (kSatR * (targetR - r) - cSatR * vr) : (-cSatR * vr)
                    let aRadial = -cancelAlpha * (centrifugal + gR) + min(max(radialTrack, -600.0), 600.0)

                    let cSatT = 2.6 * sqrtTidal
                    let aTang = -cancelAlpha * gT + min(max(cSatT * (vCirc - vt), -480.0), 480.0)

                    acc[idx].dx += aRadial * rx + aTang * tx
                    acc[idx].dy += aRadial * ry + aTang * ty
                }
            }

            // 3. Soft galactic halo containment inside system's smooth elliptical envelope (no hard bounce).
            let safeRx = max(region.radiusX, 40.0)
            let safeRy = max(region.radiusY, 40.0)
            let relX = pos.x - region.center.x
            let relY = pos.y - region.center.y
            let u = hypot(relX / safeRx, relY / safeRy)
            if u > 0.90 {
                let excess = min((u - 0.90) / 0.10, 2.5)
                let dCenter = max(hypot(relX, relY), 1.0)
                let ix = -relX / dCenter
                let iy = -relY / dCenter
                let haloPull = 440.0 * excess * excess
                acc[idx].dx += haloPull * ix
                acc[idx].dy += haloPull * iy

                let vOut = -(vel.dx * ix + vel.dy * iy)
                if vOut > 0 {
                    acc[idx].dx += 3.8 * vOut * ix
                    acc[idx].dy += 3.8 * vOut * iy
                }
            }
        }

        // 4. Co-orbital ring angular shepherding keeping satellites evenly spaced on shared rings.
        for (sysID, core) in coreStateBySystem {
            let satIndices = bodies.indices.filter { idx in
                let b = bodies[idx]
                return b.systemID == sysID && !b.isPrimary && !b.isDragging && !b.isLocked && b.targetOrbitRadius > 1.0
            }.sorted { bodies[$0].targetOrbitRadius < bodies[$1].targetOrbitRadius }
            guard satIndices.count >= 2 else { continue }

            var clusters: [[Int]] = []
            for sIdx in satIndices {
                if let lastCluster = clusters.last,
                   let lastIdx = lastCluster.last,
                   abs(bodies[sIdx].targetOrbitRadius - bodies[lastIdx].targetOrbitRadius) <= 24.0 {
                    clusters[clusters.count - 1].append(sIdx)
                } else {
                    clusters.append([sIdx])
                }
            }

            func wrapPos(_ a: CGFloat) -> CGFloat {
                var v = a
                while v <= 0 { v += 2.0 * .pi }
                while v > 2.0 * .pi { v -= 2.0 * .pi }
                return v
            }

            for cluster in clusters where cluster.count >= 2 {
                let ordered = cluster.map { idx -> (idx: Int, angle: CGFloat, r: CGFloat, tx: CGFloat, ty: CGFloat) in
                    let dx = positions[idx].x - core.pos.x
                    let dy = positions[idx].y - core.pos.y
                    let r = max(hypot(dx, dy), 1.0)
                    return (idx, atan2(dy, dx), r, -dy / r, dx / r)
                }.sorted { $0.angle < $1.angle }

                let m = ordered.count
                for p in 0..<m {
                    let cur = ordered[p]
                    let prev = ordered[(p - 1 + m) % m]
                    let next = ordered[(p + 1) % m]

                    let gapBack = wrapPos(cur.angle - prev.angle)
                    let gapFwd = wrapPos(next.angle - cur.angle)
                    var aShepherd = 1.2 * tidal * cur.r * (gapFwd - gapBack)

                    let safeAngleFwd = (bodies[cur.idx].radius + bodies[next.idx].radius + 20.0) / max(cur.r, 40.0)
                    let safeAngleBack = (bodies[cur.idx].radius + bodies[prev.idx].radius + 20.0) / max(cur.r, 40.0)
                    if gapFwd < safeAngleFwd {
                        aShepherd -= 4.0 * tidal * cur.r * (safeAngleFwd - gapFwd)
                    }
                    if gapBack < safeAngleBack {
                        aShepherd += 4.0 * tidal * cur.r * (safeAngleBack - gapBack)
                    }

                    aShepherd = min(max(aShepherd, -320.0), 320.0)
                    acc[cur.idx].dx += aShepherd * cur.tx
                    acc[cur.idx].dy += aShepherd * cur.ty
                }
            }
        }
    }

    // MARK: Symplectic Velocity Verlet Step

    mutating func step(
        dt rawDt: TimeInterval,
        bounds: CGRect,
        settings: StarSettings
    ) {
        guard !bodies.isEmpty else { return }
        let clampedSettings = settings.clamped
        let clampedDt = CGFloat(min(max(rawDt, 0), StarPhysicsTuning.maxFrameStep))
        guard clampedDt > 0 else { return }

        let gravityScale = CGFloat(clampedSettings.gravityScale)
        let tidal = CGFloat(clampedSettings.tidalCircularization)
        let wallE = tidal > 0.001 ? StarPhysicsTuning.dampedWallRestitution : StarPhysicsTuning.wallRestitution
        let collisionE = tidal > 0.001 ? StarPhysicsTuning.stabilizedCollisionRestitution : StarPhysicsTuning.collisionRestitution
        let substeps = max(1, StarPhysicsTuning.substeps)
        let subDt = clampedDt / CGFloat(substeps)

        var positions = bodies.map(\.position)
        var acc = computeAccelerations(positions: positions, gravityScale: gravityScale)
        applyStabilizationForces(into: &acc, positions: positions, bounds: bounds, gravityScale: gravityScale, tidal: tidal)

        for _ in 0..<substeps {
            // 1. Half-kick velocity + full-step drift position
            for idx in bodies.indices {
                guard !bodies[idx].isDragging && !bodies[idx].isLocked else {
                    bodies[idx].velocity = .zero
                    continue
                }
                bodies[idx].velocity.dx += 0.5 * acc[idx].dx * subDt
                bodies[idx].velocity.dy += 0.5 * acc[idx].dy * subDt
                bodies[idx].position.x += bodies[idx].velocity.dx * subDt
                bodies[idx].position.y += bodies[idx].velocity.dy * subDt
            }

            // 2. Recompute pairwise isolated Newtonian accelerations + stability triad at new positions
            positions = bodies.map(\.position)
            acc = computeAccelerations(positions: positions, gravityScale: gravityScale)
            applyStabilizationForces(into: &acc, positions: positions, bounds: bounds, gravityScale: gravityScale, tidal: tidal)

            // 3. Second half-kick velocity
            for idx in bodies.indices {
                guard !bodies[idx].isDragging && !bodies[idx].isLocked else {
                    bodies[idx].acceleration = .zero
                    continue
                }
                bodies[idx].velocity.dx += 0.5 * acc[idx].dx * subDt
                bodies[idx].velocity.dy += 0.5 * acc[idx].dy * subDt
                bodies[idx].acceleration = acc[idx]
                bodies[idx].velocity = clampVector(bodies[idx].velocity, maxMagnitude: StarPhysicsTuning.maxSpeed)
            }

            // 4. Momentum-conserving elastic collisions strictly within the same star system
            resolvePairwiseCollisions(restitution: collisionE)

            // 5. Soft safety desktop boundary guard
            resolveWallBounds(bounds: bounds, restitution: wallE)
            positions = bodies.map(\.position)
        }

        // Update luminous orbital trails
        let maxTrail = clampedSettings.orbitTrailLength
        for idx in bodies.indices {
            if bodies[idx].isDragging {
                bodies[idx].trail.removeAll(keepingCapacity: true)
                continue
            }
            let pos = bodies[idx].position
            if let last = bodies[idx].trail.last {
                if hypot(pos.x - last.x, pos.y - last.y) >= StarPhysicsTuning.trailSampleDistance {
                    bodies[idx].trail.append(pos)
                }
            } else {
                bodies[idx].trail.append(pos)
            }
            if bodies[idx].trail.count > maxTrail {
                bodies[idx].trail.removeFirst(bodies[idx].trail.count - maxTrail)
            }
        }
    }

    private mutating func resolvePairwiseCollisions(restitution e: CGFloat) {
        let count = bodies.count
        guard count > 1 else { return }

        for i in 0..<(count - 1) {
            for j in (i + 1)..<count {
                // Distinct star systems never collide.
                if bodies[i].systemID != bodies[j].systemID { continue }

                var a = bodies[i]
                var b = bodies[j]
                let invA = a.inverseMass
                let invB = b.inverseMass
                let invSum = invA + invB
                guard invSum > 0 else { continue }

                let dx = b.position.x - a.position.x
                let dy = b.position.y - a.position.y
                let dist = hypot(dx, dy)
                let minDist = a.radius + b.radius
                guard dist < minDist else { continue }

                let normal: CGVector
                if dist > 1e-4 {
                    normal = CGVector(dx: dx / dist, dy: dy / dist)
                } else {
                    let seed = (a.id + ":" + b.id).unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                    let angle = CGFloat(abs(seed) % 360) * .pi / 180.0
                    normal = CGVector(dx: cos(angle), dy: sin(angle))
                }

                // Inverse-mass overlap separation
                let overlap = minDist - max(dist, 0)
                a.position.x -= normal.dx * overlap * (invA / invSum)
                a.position.y -= normal.dy * overlap * (invA / invSum)
                b.position.x += normal.dx * overlap * (invB / invSum)
                b.position.y += normal.dy * overlap * (invB / invSum)

                // Exact 2D momentum-conserving elastic impulse along contact normal
                let rvx = b.velocity.dx - a.velocity.dx
                let rvy = b.velocity.dy - a.velocity.dy
                let velAlongNormal = rvx * normal.dx + rvy * normal.dy
                if velAlongNormal < 0 {
                    let impulseMag = -(1.0 + e) * velAlongNormal / invSum
                    let ix = impulseMag * normal.dx
                    let iy = impulseMag * normal.dy
                    if !a.isDragging && !a.isLocked {
                        a.velocity.dx -= ix * invA
                        a.velocity.dy -= iy * invA
                    }
                    if !b.isDragging && !b.isLocked {
                        b.velocity.dx += ix * invB
                        b.velocity.dy += iy * invB
                    }
                }

                bodies[i] = a
                bodies[j] = b
            }
        }
    }

    private mutating func resolveWallBounds(bounds: CGRect, restitution wallE: CGFloat) {
        for idx in bodies.indices {
            let r = bodies[idx].radius
            let minX = bounds.minX + r
            let maxX = bounds.maxX - r
            let minY = bounds.minY + r
            let maxY = bounds.maxY - r

            if maxX >= minX {
                if bodies[idx].position.x < minX {
                    bodies[idx].position.x = minX
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dx < 0 {
                        bodies[idx].velocity.dx = -bodies[idx].velocity.dx * wallE
                    }
                } else if bodies[idx].position.x > maxX {
                    bodies[idx].position.x = maxX
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dx > 0 {
                        bodies[idx].velocity.dx = -bodies[idx].velocity.dx * wallE
                    }
                }
            } else {
                bodies[idx].position.x = bounds.midX
            }

            if maxY >= minY {
                if bodies[idx].position.y < minY {
                    bodies[idx].position.y = minY
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dy < 0 {
                        bodies[idx].velocity.dy = -bodies[idx].velocity.dy * wallE
                    }
                } else if bodies[idx].position.y > maxY {
                    bodies[idx].position.y = maxY
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dy > 0 {
                        bodies[idx].velocity.dy = -bodies[idx].velocity.dy * wallE
                    }
                }
            } else {
                bodies[idx].position.y = bounds.midY
            }
        }
    }

    // MARK: Multi-System Grid Region Layout

    /// Computes non-overlapping elliptical territories for one or more independent star systems.
    static func computeSystemRegions(
        groupSpecs: [(id: String, title: String, count: Int, accentHex: String)],
        bounds: CGRect,
        spacingScale: CGFloat,
        savedCenters: [String: CGPoint] = [:]
    ) -> [StarSystemRegion] {
        guard !groupSpecs.isEmpty else { return [] }
        let safeSpacing = min(max(spacingScale.isFinite ? spacingScale : 1.0, 0.7), 1.4)

        if groupSpecs.count == 1 {
            let g = groupSpecs[0]
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            return [
                StarSystemRegion(
                    id: g.id,
                    title: g.title,
                    center: center,
                    radiusX: min(bounds.width * 0.47, max(180.0, bounds.width * 0.44 * safeSpacing)),
                    radiusY: min(bounds.height * 0.45, max(160.0, bounds.height * 0.41 * safeSpacing)),
                    accentHex: g.accentHex
                )
            ]
        }

        let count = groupSpecs.count
        let aspect = Double(max(bounds.width, 1.0) / max(bounds.height, 1.0))
        let cols = max(1, Int(ceil(sqrt(Double(count) * aspect))))
        let rows = Int(ceil(Double(count) / Double(cols)))
        let cellW = bounds.width / CGFloat(cols)
        let cellH = bounds.height / CGFloat(rows)
        let radiusX = max(90.0, min(cellW * 0.46, cellW * 0.42 * safeSpacing))
        let radiusY = max(84.0, min(cellH * 0.44, cellH * 0.40 * safeSpacing))

        var output: [StarSystemRegion] = []
        output.reserveCapacity(count)

        for (index, g) in groupSpecs.enumerated() {
            let row = index / cols
            let col = index % cols
            // Center last incomplete row horizontally for clean visual balance.
            let itemsInRow = (row == rows - 1) ? (count - row * cols) : cols
            let rowOffset = (CGFloat(cols - itemsInRow) * cellW) * 0.5
            let defaultCenter = CGPoint(
                x: bounds.minX + rowOffset + (CGFloat(col) + 0.5) * cellW,
                y: bounds.maxY - (CGFloat(row) + 0.5) * cellH
            )
            let center: CGPoint
            if let saved = savedCenters[g.id] {
                let mx = min(radiusX * 0.65, 90.0)
                let my = min(radiusY * 0.65, 80.0)
                center = CGPoint(
                    x: min(max(saved.x, bounds.minX + mx), bounds.maxX - mx),
                    y: min(max(saved.y, bounds.minY + my), bounds.maxY - my)
                )
            } else {
                center = defaultCenter
            }
            output.append(
                StarSystemRegion(
                    id: g.id,
                    title: g.title,
                    center: center,
                    radiusX: radiusX,
                    radiusY: radiusY,
                    accentHex: g.accentHex
                )
            )
        }
        return output
    }

    // MARK: Hierarchical Keplerian Orbital Arrangement

    /// Arranges every star system independently into a serene, hierarchical solar-system layout:
    /// the heaviest member serves as the dominant central primary star while lighter members
    /// orbit on evenly spaced, non-overlapping circular Keplerian lanes with zero net momentum.
    mutating func arrangeInStableOrbits(
        bounds: CGRect,
        gravityScale: CGFloat,
        spacingScale: CGFloat = 1.0,
        enforceHierarchy: Bool = true
    ) {
        guard !bodies.isEmpty else { return }
        let safeSpacing = min(max(spacingScale.isFinite ? spacingScale : 1.0, 0.7), 1.4)

        if systems.isEmpty {
            let uniqueIDs = Set(bodies.map(\.systemID))
            if uniqueIDs.count <= 1 {
                let sysID = uniqueIDs.first ?? Self.defaultSystemID
                systems = [
                    StarSystemRegion(
                        id: sysID,
                        title: "",
                        center: CGPoint(x: bounds.midX, y: bounds.midY),
                        radiusX: min(bounds.width * 0.47, max(180.0, bounds.width * 0.44 * safeSpacing)),
                        radiusY: min(bounds.height * 0.45, max(160.0, bounds.height * 0.41 * safeSpacing)),
                        accentHex: "#FFD166"
                    )
                ]
            } else {
                let grouped = Dictionary(grouping: bodies, by: \.systemID)
                let specs = grouped.keys.sorted().map { key in
                    let members = grouped[key] ?? []
                    return (id: key, title: key, count: members.count, accentHex: members.first?.accentHex ?? "#FFD166")
                }
                systems = Self.computeSystemRegions(groupSpecs: specs, bounds: bounds, spacingScale: safeSpacing)
            }
        }

        let systemByID = Dictionary(uniqueKeysWithValues: systems.map { ($0.id, $0) })
        let indicesBySystem = Dictionary(grouping: bodies.indices, by: { bodies[$0].systemID })

        for (sysID, rawIndices) in indicesBySystem {
            let region = systemByID[sysID] ?? StarSystemRegion(
                id: sysID,
                title: "",
                center: CGPoint(x: bounds.midX, y: bounds.midY),
                radiusX: bounds.width * 0.45,
                radiusY: bounds.height * 0.42,
                accentHex: "#FFD166"
            )
            let center = region.center

            let sorted = rawIndices.sorted { a, b in
                if abs(bodies[a].rawMass - bodies[b].rawMass) > 1e-4 {
                    return bodies[a].rawMass > bodies[b].rawMass
                }
                return bodies[a].id < bodies[b].id
            }

            if sorted.count == 1 {
                let soloIdx = sorted[0]
                bodies[soloIdx].isPrimary = true
                bodies[soloIdx].coreSlotIndex = 0
                bodies[soloIdx].coreCount = 1
                bodies[soloIdx].targetOrbitRadius = 0
                bodies[soloIdx].position = center
                bodies[soloIdx].velocity = .zero
                bodies[soloIdx].mass = bodies[soloIdx].rawMass
                bodies[soloIdx].trail.removeAll(keepingCapacity: true)
                continue
            }

            // Detect equal / near-equal top-mass stars to form multi-star cores:
            // K=2 binary, K=3 Lagrange equilateral triangle, K=4 symmetric quartet.
            let topRaw = bodies[sorted[0]].rawMass
            var coreIndices: [Int] = []
            for idx in sorted {
                if coreIndices.count < 4 && (bodies[idx].rawMass / max(topRaw, 0.01)) >= 0.88 {
                    coreIndices.append(idx)
                } else {
                    break
                }
            }
            let k = max(1, coreIndices.count)
            let satellites = Array(sorted.dropFirst(k))
            let minDim = min(region.radiusX, region.radiusY)
            let isCompactMulti = systems.count > 1
            let phaseSeed = CGFloat(abs(sysID.hashValue % 360)) * .pi / 180.0

            let totalCoreMass: CGFloat
            let avgCoreRadius: CGFloat
            let rCore: CGFloat

            if k == 1 {
                let primaryIdx = coreIndices[0]
                let pMass = enforceHierarchy ? max(bodies[primaryIdx].rawMass, 220.0) : bodies[primaryIdx].rawMass
                bodies[primaryIdx].mass = pMass
                bodies[primaryIdx].isPrimary = true
                bodies[primaryIdx].coreSlotIndex = 0
                bodies[primaryIdx].coreCount = 1
                bodies[primaryIdx].targetOrbitRadius = 0
                bodies[primaryIdx].position = center
                bodies[primaryIdx].velocity = .zero
                bodies[primaryIdx].trail.removeAll(keepingCapacity: true)
                totalCoreMass = pMass
                avgCoreRadius = bodies[primaryIdx].radius
                rCore = 0
            } else {
                let coreStarMass = enforceHierarchy ? max(topRaw, 180.0) : topRaw
                var mSum: CGFloat = 0
                var maxCoreR: CGFloat = 0
                var rSum: CGFloat = 0
                for cIdx in coreIndices {
                    let m = enforceHierarchy ? coreStarMass : bodies[cIdx].rawMass
                    bodies[cIdx].mass = m
                    mSum += m
                    maxCoreR = max(maxCoreR, bodies[cIdx].radius)
                    rSum += bodies[cIdx].radius
                }
                totalCoreMass = mSum
                avgCoreRadius = rSum / CGFloat(k)

                let sinStep = max(sin(.pi / CGFloat(k)), 0.25)
                if satellites.isEmpty {
                    let desiredRCore = (maxCoreR * 2.5 + 32.0) / (2.0 * sinStep)
                    let maxAllowedRCore = minDim * 0.56
                    let minAllowedRCore = maxCoreR * 1.35 + 12.0
                    rCore = min(max(desiredRCore, maxCoreR * 1.45 + 16.0), max(minAllowedRCore, maxAllowedRCore))
                } else {
                    let coreEdgeGap: CGFloat = isCompactMulti ? 22.0 : 34.0
                    let desiredRCore = (2.0 * maxCoreR + coreEdgeGap) / (2.0 * sinStep)
                    let minAllowedRCore = (2.0 * maxCoreR + 16.0) / (2.0 * sinStep)
                    let maxAllowedRCore = minDim * (isCompactMulti ? 0.28 : 0.30)
                    rCore = min(max(desiredRCore, minAllowedRCore), max(minAllowedRCore, maxAllowedRCore))
                }

                let perStarMass = totalCoreMass / CGFloat(k)
                let vCore = Self.computeRegularPolygonCentripetalSpeed(
                    count: k,
                    coreMass: perStarMass,
                    radius: rCore,
                    bodyRadius: avgCoreRadius,
                    gravityScale: gravityScale
                )

                for (slot, cIdx) in coreIndices.enumerated() {
                    let angle = phaseSeed + (2.0 * .pi * CGFloat(slot) / CGFloat(k))
                    let rawPos = CGPoint(
                        x: center.x + cos(angle) * rCore,
                        y: center.y + sin(angle) * rCore
                    )
                    let clampedPos = clampPoint(rawPos, radius: bodies[cIdx].radius, bounds: bounds)
                    let dx = clampedPos.x - center.x
                    let dy = clampedPos.y - center.y
                    let actualR = max(hypot(dx, dy), 1.0)
                    let tx = -dy / actualR
                    let ty = dx / actualR

                    bodies[cIdx].isPrimary = true
                    bodies[cIdx].coreSlotIndex = slot
                    bodies[cIdx].coreCount = k
                    bodies[cIdx].targetOrbitRadius = actualR
                    bodies[cIdx].position = clampedPos
                    bodies[cIdx].velocity = CGVector(dx: tx * vCore, dy: ty * vCore)
                    bodies[cIdx].trail.removeAll(keepingCapacity: true)
                }
            }

            // Place lighter satellites in non-overlapping concentric co-orbital rings around the core.
            if !satellites.isEmpty {
                let satCount = satellites.count
                let maxSatR = satellites.map { bodies[$0].radius }.max() ?? 26.0
                let maxCoreR = coreIndices.map { bodies[$0].radius }.max() ?? avgCoreRadius

                for (rank, sIdx) in satellites.enumerated() {
                    bodies[sIdx].isPrimary = false
                    bodies[sIdx].coreSlotIndex = 0
                    bodies[sIdx].coreCount = k
                    if enforceHierarchy {
                        let factor: CGFloat = (k == 1) ? 0.008 : 0.006
                        bodies[sIdx].mass = max(0.15, totalCoreMass * factor * pow(0.72, CGFloat(rank)))
                    } else {
                        bodies[sIdx].mass = bodies[sIdx].rawMass
                    }
                }

                let coreReach: CGFloat = (k == 1) ? maxCoreR : (rCore + maxCoreR)
                let coreClearance: CGFloat = (k == 1) ? (isCompactMulti ? 22.0 : 34.0) : (isCompactMulti ? 26.0 : 40.0)
                let rawInner: CGFloat = (k == 1)
                    ? max(coreReach + maxSatR + coreClearance, isCompactMulti ? minDim * 0.42 : 114.0)
                    : (coreReach + maxSatR + coreClearance)
                let boundsHalfMin = min(
                    center.x - bounds.minX,
                    bounds.maxX - center.x,
                    center.y - bounds.minY,
                    bounds.maxY - center.y
                )
                let maxByBounds = max(rawInner, boundsHalfMin - maxSatR - 18.0)
                let outerSafe = min(maxByBounds, max(rawInner, minDim * 0.86))
                let innerSafe = min(rawInner, outerSafe)

                let radialGap: CGFloat = isCompactMulti ? 18.0 : 26.0
                let minRingPitch = 2.0 * maxSatR + radialGap
                let maxRings = max(1, 1 + Int(floor(max(0, outerSafe - innerSafe) / max(minRingPitch, 1.0))))
                let numRings = min(satCount, maxRings)

                var ringRadii: [CGFloat] = []
                if numRings == 1 {
                    let singleR = satCount == 1
                        ? (innerSafe + (outerSafe - innerSafe) * 0.55)
                        : max(innerSafe, outerSafe - 4.0)
                    ringRadii = [singleR]
                } else {
                    for m in 0..<numRings {
                        let frac = CGFloat(m) / CGFloat(numRings - 1)
                        ringRadii.append(innerSafe + (outerSafe - innerSafe) * frac)
                    }
                }

                var ringCounts = Array(repeating: 1, count: numRings)
                var remaining = satCount - numRings
                while remaining > 0 {
                    var bestRing = numRings - 1
                    var bestScore: CGFloat = -1
                    for m in 0..<numRings {
                        let score = ringRadii[m] / CGFloat(ringCounts[m] + 1)
                        if score >= bestScore {
                            bestScore = score
                            bestRing = m
                        }
                    }
                    ringCounts[bestRing] += 1
                    remaining -= 1
                }

                var satCursor = 0
                for m in 0..<numRings {
                    let countInRing = ringCounts[m]
                    let orbitR = ringRadii[m]
                    let ringPhaseOffset = phaseSeed + 0.42 + CGFloat(m) * 1.04719755
                    for slotInRing in 0..<countInRing {
                        let sIdx = satellites[satCursor]
                        satCursor += 1
                        let angle = ringPhaseOffset + (2.0 * .pi * CGFloat(slotInRing) / CGFloat(countInRing))

                        let rawPos = CGPoint(
                            x: center.x + cos(angle) * orbitR,
                            y: center.y + sin(angle) * orbitR
                        )
                        let clampedPos = clampPoint(rawPos, radius: bodies[sIdx].radius, bounds: bounds)
                        let dx = clampedPos.x - center.x
                        let dy = clampedPos.y - center.y
                        let actualR = max(hypot(dx, dy), 1.0)

                        let effMass = enforceHierarchy ? totalCoreMass : (totalCoreMass + bodies[sIdx].mass)
                        let vCirc = Self.computeCircumbinaryCircularSpeed(
                            coreCount: k,
                            coreTotalMass: effMass,
                            coreRadius: k >= 2 ? rCore : 0,
                            orbitRadius: actualR,
                            avgCoreRadius: avgCoreRadius,
                            bodyRadius: bodies[sIdx].radius,
                            gravityScale: gravityScale
                        )

                        let tx = -dy / actualR
                        let ty = dx / actualR

                        bodies[sIdx].position = clampedPos
                        bodies[sIdx].velocity = CGVector(dx: tx * vCirc, dy: ty * vCirc)
                        bodies[sIdx].targetOrbitRadius = actualR
                        bodies[sIdx].trail.removeAll(keepingCapacity: true)
                    }
                }
            }

            // Remove per-system center-of-mass velocity drift so every system stays anchored independently.
            let sysMass = sorted.reduce(CGFloat(0)) { $0 + bodies[$1].mass }
            if sysMass > 0 {
                let vcmX = sorted.reduce(CGFloat(0)) { $0 + bodies[$1].mass * bodies[$1].velocity.dx } / sysMass
                let vcmY = sorted.reduce(CGFloat(0)) { $0 + bodies[$1].mass * bodies[$1].velocity.dy } / sysMass
                for sIdx in sorted {
                    bodies[sIdx].velocity.dx -= vcmX
                    bodies[sIdx].velocity.dy -= vcmY
                }
            }
        }

        let acc = computeAccelerations(positions: bodies.map(\.position), gravityScale: gravityScale)
        for idx in bodies.indices {
            bodies[idx].acceleration = acc[idx]
        }
    }

    /// Computes a non-overlapping Keplerian spawn position & velocity around a system's core barycenter.
    static func orbitalSpawnState(
        systemID: String = defaultSystemID,
        mass: CGFloat,
        radius: CGFloat,
        existing: [StarBody],
        regionCenter: CGPoint? = nil,
        bounds: CGRect,
        gravityScale: CGFloat
    ) -> (position: CGPoint, velocity: CGVector, targetOrbitRadius: CGFloat) {
        let peers = existing.filter { $0.systemID == systemID }
        let fallbackCenter = regionCenter ?? CGPoint(x: bounds.midX, y: bounds.midY)
        guard !peers.isEmpty else {
            return (fallbackCenter, .zero, 0)
        }

        var corePeers = peers.filter(\.isPrimary)
        if corePeers.isEmpty, let heaviest = peers.max(by: { $0.mass < $1.mass }) {
            corePeers = [heaviest]
        }

        let coreCount = corePeers.count
        let totalCoreMass = corePeers.reduce(CGFloat(0)) { $0 + max($1.mass, 0.01) }
        let avgCoreRadius = corePeers.reduce(CGFloat(0)) { $0 + $1.radius } / CGFloat(max(1, coreCount))
        let barycenter = CGPoint(
            x: corePeers.reduce(CGFloat(0)) { $0 + max($1.mass, 0.01) * $1.position.x } / max(totalCoreMass, 0.01),
            y: corePeers.reduce(CGFloat(0)) { $0 + max($1.mass, 0.01) * $1.position.y } / max(totalCoreMass, 0.01)
        )
        let baryVel = CGVector(
            dx: corePeers.reduce(CGFloat(0)) { $0 + max($1.mass, 0.01) * $1.velocity.dx } / max(totalCoreMass, 0.01),
            dy: corePeers.reduce(CGFloat(0)) { $0 + max($1.mass, 0.01) * $1.velocity.dy } / max(totalCoreMass, 0.01)
        )
        let avgCoreOrbitR = coreCount >= 2
            ? corePeers.reduce(CGFloat(0)) { $0 + hypot($1.position.x - barycenter.x, $1.position.y - barycenter.y) } / CGFloat(coreCount)
            : 0
        let maxCoreReach = corePeers.map { hypot($0.position.x - barycenter.x, $0.position.y - barycenter.y) + $0.radius }.max() ?? avgCoreRadius

        let satPeers = peers.filter { !$0.isPrimary && $0.targetOrbitRadius > 1.0 }
            .sorted { $0.targetOrbitRadius < $1.targetOrbitRadius }
        var ringClusters: [[StarBody]] = []
        for sat in satPeers {
            if let lastCluster = ringClusters.last,
               let last = lastCluster.last,
               abs(sat.targetOrbitRadius - last.targetOrbitRadius) <= 24.0 {
                ringClusters[ringClusters.count - 1].append(sat)
            } else {
                ringClusters.append([sat])
            }
        }

        let chosenPos: CGPoint
        let chosenTargetR: CGFloat

        if let bestCluster = ringClusters.max(by: { a, b in
            let rA = a.reduce(CGFloat(0)) { $0 + $1.targetOrbitRadius } / CGFloat(a.count)
            let rB = b.reduce(CGFloat(0)) { $0 + $1.targetOrbitRadius } / CGFloat(b.count)
            return (rA / CGFloat(a.count + 1)) < (rB / CGFloat(b.count + 1))
        }) {
            let ringR = bestCluster.reduce(CGFloat(0)) { $0 + $1.targetOrbitRadius } / CGFloat(bestCluster.count)
            let angles = bestCluster.map { atan2($0.position.y - barycenter.y, $0.position.x - barycenter.x) }.sorted()
            var bestAngle = angles[0] + .pi
            var bestGap: CGFloat = -1
            for i in 0..<angles.count {
                let a0 = angles[i]
                let a1 = (i + 1 < angles.count) ? angles[i + 1] : (angles[0] + 2.0 * .pi)
                let gap = a1 - a0
                if gap > bestGap {
                    bestGap = gap
                    bestAngle = a0 + gap * 0.5
                }
            }
            let raw = CGPoint(
                x: barycenter.x + cos(bestAngle) * ringR,
                y: barycenter.y + sin(bestAngle) * ringR
            )
            chosenPos = CGPoint(
                x: min(max(raw.x, bounds.minX + radius + 16), bounds.maxX - radius - 16),
                y: min(max(raw.y, bounds.minY + radius + 16), bounds.maxY - radius - 16)
            )
            chosenTargetR = ringR
        } else {
            let baseOrbit = max(maxCoreReach + radius + 48.0, 128.0)
            let goldenAngle: CGFloat = 2.399963229728653
            let angle = goldenAngle * CGFloat(peers.count + 1)
            let raw = CGPoint(
                x: barycenter.x + cos(angle) * baseOrbit,
                y: barycenter.y + sin(angle) * baseOrbit
            )
            chosenPos = CGPoint(
                x: min(max(raw.x, bounds.minX + radius + 16), bounds.maxX - radius - 16),
                y: min(max(raw.y, bounds.minY + radius + 16), bounds.maxY - radius - 16)
            )
            chosenTargetR = max(hypot(chosenPos.x - barycenter.x, chosenPos.y - barycenter.y), baseOrbit)
        }

        let dx = chosenPos.x - barycenter.x
        let dy = chosenPos.y - barycenter.y
        let dist = max(hypot(dx, dy), 1.0)
        let speed = computeCircumbinaryCircularSpeed(
            coreCount: coreCount,
            coreTotalMass: totalCoreMass + (coreCount == 1 && peers.count == 1 ? mass : 0),
            coreRadius: coreCount >= 2 ? avgCoreOrbitR : 0,
            orbitRadius: dist,
            avgCoreRadius: avgCoreRadius,
            bodyRadius: radius,
            gravityScale: gravityScale
        )

        let tx = -dy / dist
        let ty = dx / dist
        let vel = CGVector(
            dx: baryVel.dx + tx * speed,
            dy: baryVel.dy + ty * speed
        )
        return (chosenPos, vel, chosenTargetR)
    }

    // MARK: Non-Mutating Orbit Trajectory Preview

    func predictTrajectory(
        for id: String,
        steps: Int = 48,
        dt: CGFloat = 1.0 / 30.0,
        bounds: CGRect,
        gravityScale: CGFloat,
        tidalCircularization: CGFloat = 0.0
    ) -> [CGPoint] {
        guard let targetIdx = bodies.firstIndex(where: { $0.id == id }) else { return [] }
        var ghost = self
        if ghost.bodies[targetIdx].isDragging {
            let vel = ghost.bodies[targetIdx].pointerVelocity
            ghost.bodies[targetIdx].isDragging = false
            ghost.bodies[targetIdx].velocity = vel
        }
        var points: [CGPoint] = [ghost.bodies[targetIdx].position]
        points.reserveCapacity(steps + 1)
        var previewSettings = StarSettings.default
        previewSettings.gravityScale = Double(gravityScale)
        previewSettings.tidalCircularization = Double(tidalCircularization)
        previewSettings.orbitTrailLength = 24
        for _ in 0..<steps {
            ghost.step(dt: TimeInterval(dt), bounds: bounds, settings: previewSettings)
            points.append(ghost.bodies[targetIdx].position)
        }
        return points
    }

    // MARK: Physics Diagnostics

    var totalLinearMomentum: CGVector {
        bodies.reduce(.zero) { acc, b in
            guard !b.isDragging && !b.isLocked else { return acc }
            return CGVector(dx: acc.dx + b.mass * b.velocity.dx, dy: acc.dy + b.mass * b.velocity.dy)
        }
    }

    func totalMechanicalEnergy(gravityScale: CGFloat) -> CGFloat {
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0)
        var kinetic: CGFloat = 0
        for b in bodies where !b.isDragging && !b.isLocked {
            kinetic += 0.5 * b.mass * (b.velocity.dx * b.velocity.dx + b.velocity.dy * b.velocity.dy)
        }
        var potential: CGFloat = 0
        if bodies.count > 1 {
            for i in 0..<(bodies.count - 1) {
                for j in (i + 1)..<bodies.count {
                    let bi = bodies[i]
                    let bj = bodies[j]
                    if bi.systemID != bj.systemID { continue }
                    let dx = bj.position.x - bi.position.x
                    let dy = bj.position.y - bi.position.y
                    let eps = StarPhysicsTuning.softeningFactor * (bi.radius + bj.radius)
                    let dist = sqrt(dx * dx + dy * dy + eps * eps)
                    potential -= gEff * bi.mass * bj.mass / max(dist, 1e-6)
                }
            }
        }
        return kinetic + potential
    }

    // MARK: Regular K-Gon Newtonian Centripetal Orbital Speed

    /// Exact softened circular orbital speed for `count` equal-mass stars arranged on a regular
    /// polygon of circumradius `radius` (e.g., `K=2` binary, `K=3` Lagrange equilateral triangle,
    /// `K=4` symmetric quartet).
    private static func computeRegularPolygonCentripetalSpeed(
        count k: Int,
        coreMass: CGFloat,
        radius r: CGFloat,
        bodyRadius: CGFloat,
        gravityScale: CGFloat
    ) -> CGFloat {
        guard k >= 2, r > 1e-4 else { return 0 }
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0.05)
        let eps = StarPhysicsTuning.softeningFactor * (2.0 * bodyRadius)
        var ac: CGFloat = 0
        for j in 1..<k {
            let sinHalf = sin(.pi * CGFloat(j) / CGFloat(k))
            let d = 2.0 * r * sinHalf
            let denom = pow(d * d + eps * eps, 1.5)
            ac += gEff * coreMass * d * sinHalf / max(denom, 1.0)
        }
        return sqrt(max(ac * r, 0))
    }

    /// Azimuthally-averaged circular orbital speed around a single primary or rotating `K >= 2` multi-star core,
    /// accounting for the quadrupole radial gravity boost of binary/triple/quartet cores via 12-point quadrature.
    static func computeCircumbinaryCircularSpeed(
        coreCount: Int,
        coreTotalMass: CGFloat,
        coreRadius rCore: CGFloat,
        orbitRadius r: CGFloat,
        avgCoreRadius: CGFloat,
        bodyRadius: CGFloat,
        gravityScale: CGFloat
    ) -> CGFloat {
        guard r > 1e-4, coreTotalMass > 0 else { return 0 }
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0.05)
        let eps = StarPhysicsTuning.softeningFactor * (avgCoreRadius + bodyRadius)
        let pointDenom = pow(r * r + eps * eps, 1.5)
        let pointSpeed = sqrt(gEff * coreTotalMass * r * r / max(pointDenom, 1.0))
        guard coreCount >= 2, rCore > 1e-4 else { return pointSpeed }

        let samples = 12
        var radialAccSum: CGFloat = 0
        for s in 0..<samples {
            let phi = (2.0 * .pi * CGFloat(s)) / CGFloat(samples)
            let cosPhi = cos(phi)
            let dSq = r * r + rCore * rCore - 2.0 * r * rCore * cosPhi + eps * eps
            let denom = pow(max(dSq, 1.0), 1.5)
            radialAccSum += (r - rCore * cosPhi) / denom
        }
        let meanRadialAcc = (gEff * coreTotalMass * radialAccSum) / CGFloat(samples)
        guard meanRadialAcc > 0 else { return pointSpeed }
        return sqrt(meanRadialAcc * r)
    }

    // MARK: Math Helpers

    private func clampVector(_ v: CGVector, maxMagnitude: CGFloat) -> CGVector {
        let mag = hypot(v.dx, v.dy)
        guard mag.isFinite, mag > maxMagnitude else {
            return (v.dx.isFinite && v.dy.isFinite) ? v : .zero
        }
        let scale = maxMagnitude / mag
        return CGVector(dx: v.dx * scale, dy: v.dy * scale)
    }

    private func clampPoint(_ p: CGPoint, radius: CGFloat, bounds: CGRect) -> CGPoint {
        let minX = bounds.minX + radius
        let maxX = bounds.maxX - radius
        let minY = bounds.minY + radius
        let maxY = bounds.maxY - radius
        return CGPoint(
            x: maxX >= minX ? min(max(p.x, minX), maxX) : bounds.midX,
            y: maxY >= minY ? min(max(p.y, minY), maxY) : bounds.midY
        )
    }
}
