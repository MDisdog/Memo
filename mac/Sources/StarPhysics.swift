import CoreGraphics
import Foundation

// MARK: - Star Mode Physics Constants

enum StarPhysicsTuning {
    /// Scaled Newtonian gravitational constant (`pt³ / (mass · s²)`) tuned for calm, readable desktop orbits.
    static let gravitationalConstant: CGFloat = 26_000.0
    /// Plummer softening multiplier relative to sum of radii, preventing singularities on close approach.
    static let softeningFactor: CGFloat = 0.68
    /// Tighter Plummer softening when excited so close flybys feel crisp `1/r²` gravity slingshots.
    static let activeSofteningFactor: CGFloat = 0.36
    /// Elastic restitution between colliding celestial bodies in pure undamped symplectic mode (`tidal == 0`).
    static let collisionRestitution: CGFloat = 0.78
    /// Soft absorbed restitution between colliding bodies when tidal stabilization is active.
    static let stabilizedCollisionRestitution: CGFloat = 0.25
    /// Lively elastic restitution between colliding bodies when excited by user interaction.
    static let activeCollisionRestitution: CGFloat = 0.88
    /// Elastic restitution against screen boundaries in pure undamped symplectic mode (`tidal == 0`).
    static let wallRestitution: CGFloat = 0.85
    /// Soft absorbed wall restitution when galactic halo & tidal stabilization are active.
    static let dampedWallRestitution: CGFloat = 0.45
    /// Linear excitement decay rate (`s⁻¹`): full decay from `1.0` to `0.0` takes ~5.2 s.
    static let excitementDecayRate: CGFloat = 1.0 / 5.2
    /// Excitement threshold above which orbital rails & tidal circularization yield fully to Newtonian gravity.
    static let freeFlightExcitementThreshold: CGFloat = 0.48
    /// Relative impact speed (`pt/s`) required to wake colliding bodies out of calm orbits.
    static let collisionWakeSpeedThreshold: CGFloat = 45.0
    /// Relative impact speed (`pt/s`) required to emit collision sparks and a shockwave ring.
    static let sparkImpactSpeedThreshold: CGFloat = 180.0
    /// Relative impact speed (`pt/s`) required to shatter a satellite into an orbital debris stream.
    static let shatterImpactSpeedThreshold: CGFloat = 360.0
    /// Duration (`s`) disrupted debris particles orbit freely under gravity before re-accreting.
    static let disruptionStreamDuration: TimeInterval = 2.4
    /// Duration (`s`) particles swirl back together to reform an intact celestial body.
    static let disruptionAccreteDuration: TimeInterval = 1.1
    /// Duration (`s`) a polar relativistic jet shines after a tidal disruption event.
    static let jetDuration: TimeInterval = 6.6
    /// Upper bound on concurrent transient collision explosion particles.
    static let maxTransientSparks: Int = 36
    /// Upper bound on concurrent soft plasma/flash clouds.
    static let maxPlasmaClouds: Int = 8
    /// Upper bound on concurrent expanding shockwave shells.
    static let maxShockwaves: Int = 8
    /// Upper bound on stored trail points per orbital boulder shard.
    static let maxDebrisTrailPoints: Int = 5
    /// Maximum excitement imparted purely by a body-body collision.
    static let collisionMaxExcitement: CGFloat = 0.85
    /// Pointer drag speed (`pt/s`) of a primary star above which sibling bodies in its system are stirred awake.
    static let primaryShakeSpeedThreshold: CGFloat = 110.0

    /// Smooth stabilization weight in `0...1` for a body's current `excitement` (`0` = free flight, `1` = full idle settle).
    static func settleFactor(forExcitement excitement: CGFloat) -> CGFloat {
        if excitement <= 1e-4 { return 1.0 }
        if excitement >= freeFlightExcitementThreshold { return 0.0 }
        let u = 1.0 - excitement / freeFlightExcitementThreshold
        return u * u * (3.0 - 2.0 * u)
    }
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
    /// Tighter Plummer softening multiplier for crisp gravity-assist flybys in Slingshot Mode.
    static let slingshotSofteningFactor: CGFloat = 0.48
    /// Restitution between bodies in Slingshot Mode.
    static let slingshotCollisionRestitution: CGFloat = 0.65
    /// Hard cap on slingshot launch speed (`pt/s`).
    static let maxSlingshotLaunchSpeed: CGFloat = 1550.0
    /// Launch speed multiplier per point of pull-back distance (`s⁻¹`).
    static let slingshotPullGain: CGFloat = 4.6
    /// Pointer release speed (`pt/s`) above which flick velocity overrides pull-back aiming.
    static let slingshotFlickThreshold: CGFloat = 260.0
    /// Visual scale applied to projectiles waiting in the arcade slingshot queue.
    static let slingshotQueueScale: CGFloat = 0.78
    /// Minimum empty edge-to-edge gap (`pt`) between the ready projectile and the front queued body.
    static let slingshotReadyQueueGap: CGFloat = 82.0
    /// Edge-to-edge gap (`pt`) between consecutive projectiles waiting in the queue row.
    static let slingshotQueueItemGap: CGFloat = 14.0
    /// Maximum speed (`pt/s`) at which a promoted body glides forward into the launch point.
    static let slingshotAdvanceMaxSpeed: CGFloat = 165.0
    /// Proportional easing gain (`s⁻¹`) for advancing bodies entering the launch point.
    static let slingshotAdvanceResponse: CGFloat = 3.4
    /// Maximum speed (`pt/s`) at which queued bodies shift forward to close gaps.
    static let slingshotQueueShiftMaxSpeed: CGFloat = 145.0
    /// Proportional easing gain (`s⁻¹`) for queued bodies sliding to their slots.
    static let slingshotQueueShiftResponse: CGFloat = 4.2
    /// Minimum release speed (`pt/s`) required to fire a staged projectile out of the queue.
    static let slingshotLaunchMinSpeed: CGFloat = 65.0
    /// Maximum speed (`pt/s`) at which a finished projectile glides back to the queue tail.
    static let slingshotReturnMaxSpeed: CGFloat = 360.0
    /// Proportional easing gain (`s⁻¹`) for projectiles returning to the waiting queue.
    static let slingshotReturnResponse: CGFloat = 4.5
    /// Display scale converting desktop travel distance (`pt`) into playful telemetry (`km`).
    static let slingshotKmPerPoint: Double = 10.0

    static func formatDistanceKm(_ distancePt: CGFloat) -> String {
        var km = Int((Double(max(0, distancePt)) * slingshotKmPerPoint).rounded())
        if km >= 100 {
            km = ((km + 5) / 10) * 10
        }
        let formatted = String(km).reversed().enumerated().map { idx, ch in
            (idx > 0 && idx % 3 == 0) ? "\(ch)," : "\(ch)"
        }.reversed().joined()
        return "\(formatted) km"
    }
}

// MARK: - Slingshot Arcade Queue State

/// Lifecycle state of a body inside Gravity Slingshot Mode.
enum SlingshotBodyState: Equatable {
    /// Non-slingshot mode, stationary gravity well, or free-flying launched projectile.
    case free
    /// Seated at the launch point, ready to pull back and launch.
    case ready
    /// Smoothly gliding from the waiting queue forward into the launch point.
    case advancing
    /// Waiting in a row behind the launch point (`0` = front of queue).
    case queued(Int)
    /// Finished flyby and gliding smoothly back to the tail of the waiting queue.
    case returning
}

/// Optimal gravity-assist slingshot launch recommendation computed against stationary gravity wells.
struct RecommendedSlingshotTrajectory: Equatable {
    let launchPoint: CGPoint
    let suggestedPullPoint: CGPoint
    let launchVelocity: CGVector
    let path: [CGPoint]
    let peakSpeedPtPerSec: CGFloat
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

// MARK: - Tidal Disruption, Debris & Shockwave Types

/// Lifecycle of a body undergoing Roche-limit tidal disruption or high-energy impact shattering.
enum StarDisruptionPhase: Equatable {
    case intact
    case streaming(elapsed: TimeInterval)
    case accreting(elapsed: TimeInterval, targetPos: CGPoint)
}

/// Either an orbital debris shard (`!parentID.isEmpty`) belonging to a disrupted body or a transient impact spark (`parentID.isEmpty`).
struct StarDebrisFragment: Equatable {
    var parentID: String
    var systemID: String
    var position: CGPoint
    var velocity: CGVector
    var radius: CGFloat
    var accentHex: String
    var alpha: CGFloat
    var heat: CGFloat
    var lifetime: TimeInterval
    var maxLifetime: TimeInterval
    var isDust: Bool = false
    var trail: [CGPoint] = []
    var spinAngle: CGFloat = 0
    var spinRate: CGFloat = 0
    var shapeSeed: UInt32 = 0
}

/// Expanding luminous shockwave ring produced by collisions, disruptions, and re-accretion.
struct StarShockwave: Equatable {
    var center: CGPoint
    var radius: CGFloat
    var maxRadius: CGFloat
    var accentHex: String
    var alpha: CGFloat
    var lineWidth: CGFloat
    var isImplosion: Bool = false
    var rotation: CGFloat = 0
}

/// Soft expanding radial flash or nebula cloud from disruptions and condensations.
struct StarPlasmaCloud: Equatable {
    var center: CGPoint
    var velocity: CGVector
    var radius: CGFloat
    var maxRadius: CGFloat
    var accentHex: String
    var alpha: CGFloat
    var peakAlpha: CGFloat
    var heat: CGFloat
    var lifetime: TimeInterval
    var maxLifetime: TimeInterval
    var rotation: CGFloat = 0
    var rotationSpeed: CGFloat = 0
    var isFlash: Bool = false
}

/// Curved Roche-lobe overflow plasma stream siphoned from a stretched satellite toward a massive attractor.
struct StarPlasmaBridge: Equatable {
    var from: CGPoint
    var to: CGPoint
    var control: CGPoint
    var accentHex: String
    var intensity: CGFloat
    var phase: CGFloat
}

/// Opposing polar relativistic jet emitted from an attractor during/after a tidal disruption event.
struct StarRelativisticJet: Equatable {
    var attractorID: String
    var origin: CGPoint
    var axisAngle: CGFloat
    var length: CGFloat
    var maxLength: CGFloat
    var coreWidth: CGFloat
    var accentHex: String
    var intensity: CGFloat
    var elapsed: TimeInterval
    var duration: TimeInterval
}

/// Anti-solar ion & dust tail rendered behind comets and close-passing excited satellites.
struct StarCometTail: Equatable {
    var origin: CGPoint
    var direction: CGVector
    var velocityDir: CGVector
    var length: CGFloat
    var bodyRadius: CGFloat
    var accentHex: String
    var intensity: CGFloat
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
    /// Rest anchor position for gravity wells in Slingshot Mode.
    var homePosition: CGPoint? = nil
    /// Accumulated continuous duration (`s`) spent outside desktop bounds in Slingshot Mode.
    var offScreenTime: TimeInterval = 0
    /// Current arcade slingshot queue state (defaults to `.free`).
    var slingshotState: SlingshotBodyState = .free
    /// Elapsed flight time (`s`) since last slingshot launch.
    var flightTime: TimeInterval = 0
    /// Cumulative path length (`pt`) traveled since last slingshot launch.
    var flightDistancePt: CGFloat = 0
    /// Whether the projectile exited desktop bounds during the current flight.
    var hasLeftScreen: Bool = false
    /// Accumulated continuous duration (`s`) back inside desktop bounds after exiting.
    var returnedToScreenTime: TimeInterval = 0
    /// Dynamic interaction energy in `0...1` (`0` = calm stabilized orbit, `1` = excited free Newtonian flight).
    var excitement: CGFloat = 0
    /// Defers adopting a new orbital lane until an excited satellite begins settling back down.
    var needsOrbitLaneRefresh: Bool = false
    /// Active disruption/re-accretion phase (`.intact` during normal orbits).
    var disruptionPhase: StarDisruptionPhase = .intact
    /// Smoothed visual tidal spaghettification stretch in `0...1` near a massive attractor's Roche zone.
    var tidalStress: CGFloat = 0
    /// Angle (`rad`) pointing toward the dominant tidal attractor.
    var tidalAngle: CGFloat = 0
    /// Accumulated disruption damage in `0...1` while lingering inside a Roche limit.
    var tidalDamage: CGFloat = 0

    var isDisrupted: Bool {
        disruptionPhase != .intact
    }

    var isStagedInSlingshot: Bool {
        switch slingshotState {
        case .free: false
        case .ready, .advancing, .queued, .returning: true
        }
    }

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
        trail: [CGPoint] = [],
        homePosition: CGPoint? = nil,
        offScreenTime: TimeInterval = 0,
        slingshotState: SlingshotBodyState = .free,
        flightTime: TimeInterval = 0,
        flightDistancePt: CGFloat = 0,
        hasLeftScreen: Bool = false,
        returnedToScreenTime: TimeInterval = 0,
        excitement: CGFloat = 0,
        needsOrbitLaneRefresh: Bool = false,
        disruptionPhase: StarDisruptionPhase = .intact,
        tidalStress: CGFloat = 0,
        tidalAngle: CGFloat = 0,
        tidalDamage: CGFloat = 0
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
        self.homePosition = homePosition
        self.offScreenTime = max(0, offScreenTime)
        self.slingshotState = slingshotState
        self.flightTime = max(0, flightTime)
        self.flightDistancePt = max(0, flightDistancePt)
        self.hasLeftScreen = hasLeftScreen
        self.returnedToScreenTime = max(0, returnedToScreenTime)
        self.excitement = min(max(excitement, 0), 1)
        self.needsOrbitLaneRefresh = needsOrbitLaneRefresh
        self.disruptionPhase = disruptionPhase
        self.tidalStress = min(max(tidalStress, 0), 1)
        self.tidalAngle = tidalAngle
        self.tidalDamage = min(max(tidalDamage, 0), 1)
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
    private(set) var dragOriginByID: [String: CGPoint] = [:]
    private(set) var slingshotLaunchPoint: CGPoint? = nil
    private(set) var trailRevision: UInt64 = 0
    private(set) var debris: [StarDebrisFragment] = []
    private(set) var shockwaves: [StarShockwave] = []
    private(set) var plasmaClouds: [StarPlasmaCloud] = []
    private(set) var plasmaBridges: [StarPlasmaBridge] = []
    private(set) var jets: [StarRelativisticJet] = []
    private(set) var cometTails: [StarCometTail] = []
    private var effectClock: TimeInterval = 0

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
        debris.removeAll { $0.parentID == id }
        jets.removeAll { $0.attractorID == id }
        return true
    }

    mutating func setLocked(id: String, locked: Bool) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        guard bodies[idx].isLocked != locked else { return }
        bodies[idx].isLocked = locked
        if locked {
            bodies[idx].velocity = .zero
            bodies[idx].acceleration = .zero
            bodies[idx].excitement = 0
            bodies[idx].needsOrbitLaneRefresh = false
            bodies[idx].disruptionPhase = .intact
            bodies[idx].tidalStress = 0
            bodies[idx].tidalAngle = 0
            bodies[idx].tidalDamage = 0
            debris.removeAll { $0.parentID == id }
        }
    }

    mutating func clearTrails() {
        var didClear = false
        for idx in bodies.indices {
            if !bodies[idx].trail.isEmpty {
                bodies[idx].trail.removeAll(keepingCapacity: true)
                didClear = true
            }
        }
        if didClear {
            trailRevision &+= 1
        }
    }

    // MARK: Slingshot Launch Point & Arcade Queue Helpers

    static func defaultSlingshotLaunchPoint(in bounds: CGRect) -> CGPoint {
        CGPoint(
            x: bounds.minX + bounds.width * 0.30,
            y: bounds.minY + bounds.height * 0.28
        )
    }

    private static func clampedLaunchPoint(_ point: CGPoint, in bounds: CGRect) -> CGPoint {
        let minX = bounds.minX + 56.0
        let maxX = bounds.maxX - 56.0
        let minY = bounds.minY + 56.0
        let maxY = bounds.maxY - 64.0
        let x = maxX >= minX ? min(max(point.x, minX), maxX) : bounds.midX
        let y = maxY >= minY ? min(max(point.y, minY), maxY) : bounds.midY
        return CGPoint(x: x, y: y)
    }

    func resolvedSlingshotLaunchPoint(in bounds: CGRect) -> CGPoint {
        Self.clampedLaunchPoint(slingshotLaunchPoint ?? Self.defaultSlingshotLaunchPoint(in: bounds), in: bounds)
    }

    mutating func setSlingshotLaunchPoint(_ point: CGPoint, bounds: CGRect, snapReadyBody: Bool = true) {
        let clamped = Self.clampedLaunchPoint(point, in: bounds)
        slingshotLaunchPoint = clamped
        if snapReadyBody {
            var clearedTrail = false
            for idx in bodies.indices where bodies[idx].slingshotState == .ready && !bodies[idx].isDragging {
                bodies[idx].position = clamped
                bodies[idx].velocity = .zero
                bodies[idx].acceleration = .zero
                bodies[idx].offScreenTime = 0
                if !bodies[idx].trail.isEmpty {
                    bodies[idx].trail.removeAll(keepingCapacity: true)
                    clearedTrail = true
                }
            }
            if clearedTrail {
                trailRevision &+= 1
            }
        }
    }

    func slingshotQueueDirectionX(launchPoint: CGPoint, bounds: CGRect) -> CGFloat {
        let wells = bodies.filter(\.isPrimary)
        let wellsMidX: CGFloat
        if wells.isEmpty {
            wellsMidX = bounds.midX
        } else {
            wellsMidX = wells.reduce(CGFloat(0)) { $0 + $1.position.x } / CGFloat(wells.count)
        }
        let preferredDirX: CGFloat = (launchPoint.x <= wellsMidX) ? -1.0 : 1.0
        let margin: CGFloat = 44.0
        let roomPref = preferredDirX < 0
            ? (launchPoint.x - (bounds.minX + margin))
            : ((bounds.maxX - margin) - launchPoint.x)
        let roomOpp = preferredDirX < 0
            ? ((bounds.maxX - margin) - launchPoint.x)
            : (launchPoint.x - (bounds.minX + margin))
        return (roomPref >= 190.0 || roomPref >= roomOpp) ? preferredDirX : -preferredDirX
    }

    func slingshotQueueSlotPositions(
        bounds: CGRect
    ) -> (
        launchPoint: CGPoint,
        dirX: CGFloat,
        readyRadius: CGFloat,
        slots: [String: CGPoint],
        orderedSlotCenters: [CGPoint],
        nextTailSlot: CGPoint
    ) {
        let lp = resolvedSlingshotLaunchPoint(in: bounds)
        let dirX = slingshotQueueDirectionX(launchPoint: lp, bounds: bounds)
        let scale = StarPhysicsTuning.slingshotQueueScale

        let queued = bodies.compactMap { body -> (slot: Int, body: StarBody)? in
            if case .queued(let idx) = body.slingshotState {
                return (idx, body)
            }
            return nil
        }.sorted { a, b in
            if a.slot != b.slot { return a.slot < b.slot }
            return a.body.id < b.body.id
        }

        let readyBody = bodies.first(where: { $0.slingshotState == .ready || $0.slingshotState == .advancing })
        let readyR = readyBody?.radius ?? queued.first?.body.radius ?? 30.0
        let rowDirY: CGFloat = (lp.y > bounds.midY) ? -1.0 : 1.0
        let defaultTailEffR: CGFloat = 28.0 * scale
        guard !queued.isEmpty else {
            let firstOffset = readyR + defaultTailEffR + StarPhysicsTuning.slingshotReadyQueueGap
            let minX = bounds.minX + defaultTailEffR + 24.0
            let maxX = bounds.maxX - defaultTailEffR - 24.0
            let tailX = maxX >= minX ? min(max(lp.x + dirX * firstOffset, minX), maxX) : bounds.midX
            let minY = bounds.minY + defaultTailEffR + 28.0
            let maxY = bounds.maxY - defaultTailEffR - 28.0
            let tailY = maxY >= minY ? min(max(lp.y, minY), maxY) : bounds.midY
            return (lp, dirX, readyR, [:], [], CGPoint(x: tailX, y: tailY))
        }

        let maxEffDiameter = queued.map { $0.body.radius * scale * 2.0 }.max() ?? 48.0
        let rowPitch = maxEffDiameter + 28.0
        let firstEffR = queued[0].body.radius * scale
        let firstOffset = readyR + firstEffR + StarPhysicsTuning.slingshotReadyQueueGap

        var slots: [String: CGPoint] = [:]
        var orderedCenters: [CGPoint] = []
        slots.reserveCapacity(queued.count)
        orderedCenters.reserveCapacity(queued.count)

        var row = 0
        var curX = lp.x + dirX * firstOffset
        var prevEffR = firstEffR

        for (rank, item) in queued.enumerated() {
            let curEffR = item.body.radius * scale
            if rank > 0 {
                curX += dirX * (prevEffR + curEffR + StarPhysicsTuning.slingshotQueueItemGap)
            }
            let minX = bounds.minX + curEffR + 24.0
            let maxX = bounds.maxX - curEffR - 24.0
            if rank > 0 && (curX < minX || curX > maxX) {
                row += 1
                curX = lp.x + dirX * (readyR + curEffR + StarPhysicsTuning.slingshotReadyQueueGap)
            }
            let clampedX = maxX >= minX ? min(max(curX, minX), maxX) : bounds.midX
            let rawY = lp.y + rowDirY * CGFloat(row) * rowPitch
            let minY = bounds.minY + curEffR + 28.0
            let maxY = bounds.maxY - curEffR - 28.0
            let clampedY = maxY >= minY ? min(max(rawY, minY), maxY) : bounds.midY
            let pt = CGPoint(x: clampedX, y: clampedY)
            slots[item.body.id] = pt
            orderedCenters.append(pt)
            curX = clampedX
            prevEffR = curEffR
        }

        // Compute the exact slot immediately behind the tail of the waiting queue.
        let tailEffR = prevEffR
        var nextX = curX + dirX * (prevEffR + tailEffR + StarPhysicsTuning.slingshotQueueItemGap)
        let tailMinX = bounds.minX + tailEffR + 24.0
        let tailMaxX = bounds.maxX - tailEffR - 24.0
        var nextRow = row
        if nextX < tailMinX || nextX > tailMaxX {
            nextRow += 1
            nextX = lp.x + dirX * (readyR + tailEffR + StarPhysicsTuning.slingshotReadyQueueGap)
        }
        let clampedNextX = tailMaxX >= tailMinX ? min(max(nextX, tailMinX), tailMaxX) : bounds.midX
        let rawNextY = lp.y + rowDirY * CGFloat(nextRow) * rowPitch
        let tailMinY = bounds.minY + tailEffR + 28.0
        let tailMaxY = bounds.maxY - tailEffR - 28.0
        let clampedNextY = tailMaxY >= tailMinY ? min(max(rawNextY, tailMinY), tailMaxY) : bounds.midY
        let nextTailSlot = CGPoint(x: clampedNextX, y: clampedNextY)

        return (lp, dirX, readyR, slots, orderedCenters, nextTailSlot)
    }

    mutating func promoteSlingshotQueue() {
        let hasActiveLauncher = bodies.contains { $0.slingshotState == .ready || $0.slingshotState == .advancing }
        let queuedIndices = bodies.indices.compactMap { idx -> (slot: Int, idx: Int)? in
            if case .queued(let s) = bodies[idx].slingshotState {
                return (s, idx)
            }
            return nil
        }.sorted { a, b in
            if a.slot != b.slot { return a.slot < b.slot }
            return bodies[a.idx].id < bodies[b.idx].id
        }

        var nextSlot = 0
        var clearedTrail = false
        for (rank, entry) in queuedIndices.enumerated() {
            let idx = entry.idx
            if !hasActiveLauncher && rank == 0 {
                bodies[idx].slingshotState = .advancing
                bodies[idx].velocity = .zero
                bodies[idx].acceleration = .zero
                bodies[idx].offScreenTime = 0
                if !bodies[idx].trail.isEmpty {
                    bodies[idx].trail.removeAll(keepingCapacity: true)
                    clearedTrail = true
                }
            } else {
                bodies[idx].slingshotState = .queued(nextSlot)
                nextSlot += 1
            }
        }
        if clearedTrail {
            trailRevision &+= 1
        }
    }

    mutating func normalizeSlingshotQueue() {
        promoteSlingshotQueue()
    }

    mutating func reloadSlingshotQueue(bounds: CGRect) {
        let lp = resolvedSlingshotLaunchPoint(in: bounds)
        slingshotLaunchPoint = lp

        let projectiles = bodies.indices.filter { !bodies[$0].isPrimary }.sorted { a, b in
            if abs(bodies[a].rawMass - bodies[b].rawMass) > 1e-4 {
                return bodies[a].rawMass > bodies[b].rawMass
            }
            return bodies[a].id < bodies[b].id
        }

        for idx in bodies.indices where bodies[idx].isPrimary {
            bodies[idx].slingshotState = .free
            bodies[idx].isLocked = false
            bodies[idx].velocity = .zero
            bodies[idx].acceleration = .zero
            bodies[idx].offScreenTime = 0
            bodies[idx].flightTime = 0
            bodies[idx].flightDistancePt = 0
            bodies[idx].hasLeftScreen = false
            bodies[idx].returnedToScreenTime = 0
            bodies[idx].trail.removeAll(keepingCapacity: true)
            if let home = bodies[idx].homePosition {
                bodies[idx].position = home
            }
        }

        for (rank, pIdx) in projectiles.enumerated() {
            bodies[pIdx].slingshotState = (rank == 0) ? .ready : .queued(rank - 1)
            bodies[pIdx].isLocked = false
            bodies[pIdx].velocity = .zero
            bodies[pIdx].acceleration = .zero
            bodies[pIdx].pointerVelocity = .zero
            bodies[pIdx].isDragging = false
            bodies[pIdx].offScreenTime = 0
            bodies[pIdx].flightTime = 0
            bodies[pIdx].flightDistancePt = 0
            bodies[pIdx].hasLeftScreen = false
            bodies[pIdx].returnedToScreenTime = 0
            bodies[pIdx].excitement = 0
            bodies[pIdx].needsOrbitLaneRefresh = false
            bodies[pIdx].disruptionPhase = .intact
            bodies[pIdx].tidalStress = 0
            bodies[pIdx].tidalAngle = 0
            bodies[pIdx].tidalDamage = 0
            bodies[pIdx].trail.removeAll(keepingCapacity: true)
            if rank == 0 {
                bodies[pIdx].position = lp
            }
        }

        if projectiles.count > 1 {
            let layout = slingshotQueueSlotPositions(bounds: bounds)
            for pIdx in projectiles.dropFirst() {
                if let slotPos = layout.slots[bodies[pIdx].id] {
                    bodies[pIdx].position = slotPos
                }
            }
        }

        dragOriginByID.removeAll(keepingCapacity: true)
        pointerSamples.removeAll(keepingCapacity: true)
        debris.removeAll(keepingCapacity: true)
        shockwaves.removeAll(keepingCapacity: true)
        plasmaClouds.removeAll(keepingCapacity: true)
        plasmaBridges.removeAll(keepingCapacity: true)
        jets.removeAll(keepingCapacity: true)
        cometTails.removeAll(keepingCapacity: true)
        trailRevision &+= 1
    }

    mutating func stageNewSlingshotProjectile(id: String, bounds: CGRect) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        let lp = resolvedSlingshotLaunchPoint(in: bounds)
        slingshotLaunchPoint = lp

        let hasLauncher = bodies.contains {
            $0.id != id && ($0.slingshotState == .ready || $0.slingshotState == .advancing)
        }
        bodies[idx].isPrimary = false
        bodies[idx].coreSlotIndex = 0
        bodies[idx].targetOrbitRadius = 0
        bodies[idx].homePosition = nil
        bodies[idx].mass = bodies.count == 1 ? max(bodies[idx].rawMass, 1.0) : 0.25
        bodies[idx].velocity = .zero
        bodies[idx].acceleration = .zero
        bodies[idx].pointerVelocity = .zero
        bodies[idx].offScreenTime = 0
        bodies[idx].excitement = 0
        bodies[idx].needsOrbitLaneRefresh = false
        bodies[idx].disruptionPhase = .intact
        bodies[idx].tidalStress = 0
        bodies[idx].tidalAngle = 0
        bodies[idx].tidalDamage = 0
        bodies[idx].trail.removeAll(keepingCapacity: true)

        if !hasLauncher {
            bodies[idx].slingshotState = .ready
            bodies[idx].position = lp
        } else {
            let maxSlot = bodies.compactMap { body -> Int? in
                guard body.id != id else { return nil }
                if case .queued(let s) = body.slingshotState { return s }
                return nil
            }.max() ?? -1
            bodies[idx].slingshotState = .queued(maxSlot + 1)
            let layout = slingshotQueueSlotPositions(bounds: bounds)
            bodies[idx].position = layout.slots[id] ?? lp
        }
        trailRevision &+= 1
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
        bodies[idx].offScreenTime = 0
        if !bodies[idx].trail.isEmpty {
            bodies[idx].trail.removeAll(keepingCapacity: true)
            trailRevision &+= 1
        }
        if bodies[idx].slingshotState == .ready || bodies[idx].slingshotState == .advancing {
            dragOriginByID[id] = slingshotLaunchPoint ?? point
        } else {
            dragOriginByID[id] = point
        }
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

        // Shaking a primary star stirs all free bodies in its own system into lively Newtonian motion.
        if bodies[idx].isPrimary {
            let dragSpeed = hypot(bodies[idx].pointerVelocity.dx, bodies[idx].pointerVelocity.dy)
            if dragSpeed >= StarPhysicsTuning.primaryShakeSpeedThreshold {
                let stirExcite = min(0.95, 0.45 + (dragSpeed - StarPhysicsTuning.primaryShakeSpeedThreshold) / 550.0)
                let sysID = bodies[idx].systemID
                for peerIdx in bodies.indices where peerIdx != idx {
                    guard bodies[peerIdx].systemID == sysID,
                          !bodies[peerIdx].isDragging,
                          !bodies[peerIdx].isLocked else { continue }
                    if stirExcite > bodies[peerIdx].excitement {
                        bodies[peerIdx].excitement = stirExcite
                    }
                    if !bodies[peerIdx].isPrimary {
                        bodies[peerIdx].needsOrbitLaneRefresh = true
                    }
                }
            }
        }
    }

    /// Computes the slingshot launch velocity for a dragged projectile from either fast flick or pull-back tension.
    func slingshotLaunchVelocity(for id: String) -> CGVector {
        guard let body = body(id: id), !body.isPrimary else { return .zero }
        let flickSpeed = hypot(body.pointerVelocity.dx, body.pointerVelocity.dy)
        if flickSpeed >= StarPhysicsTuning.slingshotFlickThreshold {
            return clampVector(
                CGVector(dx: body.pointerVelocity.dx * 1.35, dy: body.pointerVelocity.dy * 1.35),
                maxMagnitude: StarPhysicsTuning.maxSlingshotLaunchSpeed
            )
        }
        if let origin = dragOriginByID[id] {
            let pullX = origin.x - body.position.x
            let pullY = origin.y - body.position.y
            if hypot(pullX, pullY) >= 18.0 {
                return clampVector(
                    CGVector(dx: pullX * StarPhysicsTuning.slingshotPullGain, dy: pullY * StarPhysicsTuning.slingshotPullGain),
                    maxMagnitude: StarPhysicsTuning.maxSlingshotLaunchSpeed
                )
            }
        }
        return .zero
    }

    mutating func endDrag(id: String, time: TimeInterval = 0, slingshotMode: Bool = false) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        if slingshotMode {
            var releaseFlick = BubblePhysicsWorld.computeFlickVelocity(from: pointerSamples, releaseTime: time)
            if releaseFlick == .zero,
               let last = pointerSamples.last,
               abs(time - last.time) <= 1e-5 {
                releaseFlick = bodies[idx].pointerVelocity
            }
            bodies[idx].pointerVelocity = clampVector(releaseFlick, maxMagnitude: StarPhysicsTuning.maxFlickSpeed)
            if bodies[idx].isPrimary {
                bodies[idx].homePosition = bodies[idx].position
                bodies[idx].velocity = .zero
                bodies[idx].acceleration = .zero
                bodies[idx].pointerVelocity = .zero
                bodies[idx].isDragging = false
            } else {
                let launchVel = slingshotLaunchVelocity(for: id)
                let launchSpeed = hypot(launchVel.dx, launchVel.dy)
                let state = bodies[idx].slingshotState
                bodies[idx].isDragging = false
                bodies[idx].pointerVelocity = .zero

                switch state {
                case .ready, .advancing:
                    if launchSpeed >= StarPhysicsTuning.slingshotLaunchMinSpeed {
                        bodies[idx].slingshotState = .free
                        bodies[idx].velocity = launchVel
                        bodies[idx].offScreenTime = 0
                        bodies[idx].flightTime = 0
                        bodies[idx].flightDistancePt = 0
                        bodies[idx].hasLeftScreen = false
                        bodies[idx].returnedToScreenTime = 0
                        promoteSlingshotQueue()
                    } else {
                        bodies[idx].slingshotState = .ready
                        bodies[idx].velocity = .zero
                        bodies[idx].acceleration = .zero
                        bodies[idx].offScreenTime = 0
                    }
                case .queued:
                    if launchSpeed >= StarPhysicsTuning.slingshotLaunchMinSpeed {
                        bodies[idx].slingshotState = .free
                        bodies[idx].velocity = launchVel
                        bodies[idx].offScreenTime = 0
                        bodies[idx].flightTime = 0
                        bodies[idx].flightDistancePt = 0
                        bodies[idx].hasLeftScreen = false
                        bodies[idx].returnedToScreenTime = 0
                        normalizeSlingshotQueue()
                    } else {
                        bodies[idx].velocity = .zero
                        bodies[idx].acceleration = .zero
                        bodies[idx].offScreenTime = 0
                    }
                case .returning:
                    if launchSpeed >= StarPhysicsTuning.slingshotLaunchMinSpeed {
                        bodies[idx].slingshotState = .free
                        bodies[idx].velocity = launchVel
                        bodies[idx].offScreenTime = 0
                        bodies[idx].flightTime = 0
                        bodies[idx].flightDistancePt = 0
                        bodies[idx].hasLeftScreen = false
                        bodies[idx].returnedToScreenTime = 0
                    } else {
                        bodies[idx].velocity = .zero
                        bodies[idx].acceleration = .zero
                        bodies[idx].offScreenTime = 0
                    }
                case .free:
                    bodies[idx].velocity = launchVel
                    bodies[idx].offScreenTime = 0
                    if launchSpeed >= StarPhysicsTuning.slingshotLaunchMinSpeed {
                        bodies[idx].flightTime = 0
                        bodies[idx].flightDistancePt = 0
                        bodies[idx].hasLeftScreen = false
                        bodies[idx].returnedToScreenTime = 0
                    }
                }
            }
            if !bodies[idx].trail.isEmpty {
                bodies[idx].trail.removeAll(keepingCapacity: true)
            }
            trailRevision &+= 1
            dragOriginByID.removeValue(forKey: id)
            pointerSamples.removeAll(keepingCapacity: true)
            return
        }

        var releaseVel = BubblePhysicsWorld.computeFlickVelocity(from: pointerSamples, releaseTime: time)
        if releaseVel == .zero,
           let last = pointerSamples.last,
           abs(time - last.time) <= 1e-5 {
            releaseVel = bodies[idx].pointerVelocity
        }
        releaseVel = clampVector(releaseVel, maxMagnitude: StarPhysicsTuning.maxFlickSpeed)
        let releaseSpeed = hypot(releaseVel.dx, releaseVel.dy)
        bodies[idx].isDragging = false
        bodies[idx].velocity = releaseVel
        bodies[idx].pointerVelocity = .zero
        bodies[idx].trail.removeAll(keepingCapacity: true)
        dragOriginByID.removeValue(forKey: id)
        pointerSamples.removeAll(keepingCapacity: true)

        let releaseExcite: CGFloat = releaseSpeed >= 40.0
            ? min(1.0, 0.52 + (releaseSpeed - 40.0) / 380.0)
            : 0.35
        bodies[idx].excitement = max(bodies[idx].excitement, releaseExcite)

        if bodies[idx].isPrimary {
            if releaseSpeed >= 80.0 {
                let wakeExcite = min(0.95, 0.45 + (releaseSpeed - 80.0) / 420.0)
                let sysID = bodies[idx].systemID
                for peerIdx in bodies.indices where peerIdx != idx {
                    guard bodies[peerIdx].systemID == sysID,
                          !bodies[peerIdx].isDragging,
                          !bodies[peerIdx].isLocked,
                          !bodies[peerIdx].isPrimary else { continue }
                    bodies[peerIdx].excitement = max(bodies[peerIdx].excitement, wakeExcite)
                    bodies[peerIdx].needsOrbitLaneRefresh = true
                }
            }
        } else {
            // Defer orbital lane adoption while excited in free flight; snap immediately for gentle placement.
            if bodies[idx].excitement >= StarPhysicsTuning.freeFlightExcitementThreshold {
                bodies[idx].needsOrbitLaneRefresh = true
            } else {
                bodies[idx].needsOrbitLaneRefresh = false
                adoptOrbitalLane(forBodyIndex: idx)
            }
        }
    }

    /// Assigns a satellite a comfortable non-overlapping orbital lane around its system core barycenter.
    private mutating func adoptOrbitalLane(forBodyIndex idx: Int) {
        guard bodies.indices.contains(idx), !bodies[idx].isPrimary else { return }
        let id = bodies[idx].id
        let sysID = bodies[idx].systemID
        let primaries = bodies.filter { $0.systemID == sysID && $0.isPrimary && $0.id != id }
        guard !primaries.isEmpty else { return }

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

    func computeAccelerations(positions: [CGPoint], gravityScale: CGFloat, slingshotMode: Bool = false) -> [CGVector] {
        let count = bodies.count
        var acc = Array(repeating: CGVector.zero, count: count)
        guard count > 1 else { return acc }
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0)

        for i in 0..<(count - 1) {
            let bi = bodies[i]
            if bi.isDisrupted || (slingshotMode && bi.isStagedInSlingshot) { continue }
            let pi = positions[i]
            let fixedI = bi.isDragging || bi.isLocked
            for j in (i + 1)..<count {
                let bj = bodies[j]
                if bj.isDisrupted || (slingshotMode && bj.isStagedInSlingshot) { continue }
                // Zero gravitational force between bodies belonging to different star systems.
                if bi.systemID != bj.systemID { continue }
                // Gravity wells in Slingshot Mode remain stationary relative to each other.
                if slingshotMode && bi.isPrimary && bj.isPrimary { continue }

                let pj = positions[j]
                let fixedJ = bj.isDragging || bj.isLocked
                if fixedI && fixedJ { continue }

                let dx = pj.x - pi.x
                let dy = pj.y - pi.y
                let softFactor: CGFloat
                if slingshotMode && (bi.isPrimary != bj.isPrimary) {
                    softFactor = StarPhysicsTuning.slingshotSofteningFactor
                } else if !slingshotMode {
                    let pairExcite = max(bi.excitement, bj.excitement)
                    if pairExcite > 0.01 {
                        let blend = min(max(pairExcite / StarPhysicsTuning.freeFlightExcitementThreshold, 0.0), 1.0)
                        softFactor = StarPhysicsTuning.softeningFactor + (StarPhysicsTuning.activeSofteningFactor - StarPhysicsTuning.softeningFactor) * blend
                    } else {
                        softFactor = StarPhysicsTuning.softeningFactor
                    }
                } else {
                    softFactor = StarPhysicsTuning.softeningFactor
                }
                let eps = softFactor * (bi.radius + bj.radius)
                let distSq = dx * dx + dy * dy + eps * eps
                let dist = sqrt(distSq)
                guard dist > 1e-6 else { continue }
                let invDist3 = 1.0 / (distSq * dist)
                let fx = gEff * dx * invDist3
                let fy = gEff * dy * invDist3

                if !fixedI && !(slingshotMode && bi.isPrimary) {
                    acc[i].dx += fx * bj.mass
                    acc[i].dy += fy * bj.mass
                }
                if !fixedJ && !(slingshotMode && bj.isPrimary) {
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
            if body.isDisrupted || body.isDragging || body.isLocked || body.isStagedInSlingshot { continue }
            let pos = positions[idx]
            let vel = body.velocity
            let region = systemByID[body.systemID] ?? defaultRegion
            let isSolo = (memberCounts[body.systemID] ?? 1) <= 1
            let bodySettle = StarPhysicsTuning.settleFactor(forExcitement: body.excitement)
            let bodyTidal = tidal * bodySettle
            let bodyCancelAlpha = min(max(bodyTidal, 0.0), 1.0)
            let bodySqrtTidal = sqrt(max(bodyTidal, 0.0))

            if let core = coreStateBySystem[body.systemID] {
                let coreCount = core.indices.count

                if coreCount == 1 && core.indices[0] == idx {
                    // 1a. Single-primary anchor keeping central star smoothly near system center.
                    // Softens during active excitement so flicked primaries recoil before gliding back.
                    let anchorScale: CGFloat = 0.25 + 0.75 * bodySettle
                    let toCenterX = region.center.x - pos.x
                    let toCenterY = region.center.y - pos.y
                    let kAnchor: CGFloat = (isSolo ? 1.8 : 2.4) * anchorScale
                    let cAnchor: CGFloat = (isSolo ? 2.6 : 3.2) * anchorScale
                    acc[idx].dx += kAnchor * toCenterX - cAnchor * vel.dx
                    acc[idx].dy += kAnchor * toCenterY - cAnchor * vel.dy
                } else if coreCount >= 2 && body.isPrimary {
                    // 1b. Multi-star core (binary / Lagrange triangle / symmetric quartet):
                    // barycenter anchor + feedback-linearized radial rail + symmetric phase-symmetry locking.
                    let baryAnchorScale: CGFloat = 0.30 + 0.70 * bodySettle
                    acc[idx].dx += (3.0 * (region.center.x - core.pos.x) - 3.6 * core.vel.dx) * baryAnchorScale
                    acc[idx].dy += (3.0 * (region.center.y - core.pos.y) - 3.6 * core.vel.dy) * baryAnchorScale

                    if bodyTidal > 0.001 {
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
                        let kCoreR = 5.0 * bodyTidal
                        let cCoreR = 2.1 * sqrt(kCoreR)
                        let aRadial = -bodyCancelAlpha * (centrifugal + gR) + min(max(kCoreR * (targetR - r) - cCoreR * vr, -600.0), 600.0)

                        // Maintain exact angular separation (180° binary, 120° Lagrange triple, 90° quartet) symmetrically.
                        let curAngle = atan2(dy, dx)
                        let idealAngle = core.meanPhase + (2.0 * .pi * CGFloat(body.coreSlotIndex) / CGFloat(coreCount))
                        var angleErr = idealAngle - curAngle
                        while angleErr > .pi { angleErr -= 2.0 * .pi }
                        while angleErr <= -.pi { angleErr += 2.0 * .pi }
                        let cCoreT = 3.2 * bodySqrtTidal
                        let kPhase = 2.4 * bodyTidal
                        let aTang = -bodyCancelAlpha * gT + min(max(cCoreT * (vCore - vt) + kPhase * angleErr * targetR, -500.0), 500.0)

                        acc[idx].dx += aRadial * rx + aTang * tx
                        acc[idx].dy += aRadial * ry + aTang * ty
                    }
                } else if bodyTidal > 0.001 {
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
                    let kSatR = 4.0 * bodyTidal
                    let cSatR = 2.1 * sqrt(kSatR)
                    let radialTrack = body.targetOrbitRadius > 1.0 ? (kSatR * (targetR - r) - cSatR * vr) : (-cSatR * vr)
                    let aRadial = -bodyCancelAlpha * (centrifugal + gR) + min(max(radialTrack, -600.0), 600.0)

                    let cSatT = 2.6 * bodySqrtTidal
                    let aTang = -bodyCancelAlpha * gT + min(max(cSatT * (vCirc - vt), -480.0), 480.0)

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
                let haloPull = 440.0 * excess * excess * (0.50 + 0.50 * bodySettle)
                acc[idx].dx += haloPull * ix
                acc[idx].dy += haloPull * iy

                let vOut = -(vel.dx * ix + vel.dy * iy)
                if vOut > 0 {
                    let haloDamp = 3.8 * (0.12 + 0.88 * bodySettle)
                    acc[idx].dx += haloDamp * vOut * ix
                    acc[idx].dy += haloDamp * vOut * iy
                }
            }
        }

        // 4. Co-orbital ring angular shepherding keeping satellites evenly spaced on shared rings.
        for (sysID, core) in coreStateBySystem {
            let satIndices = bodies.indices.filter { idx in
                let b = bodies[idx]
                return b.systemID == sysID && !b.isPrimary && !b.isDisrupted && !b.isDragging && !b.isLocked && b.targetOrbitRadius > 1.0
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
                    let bodySettle = StarPhysicsTuning.settleFactor(forExcitement: bodies[cur.idx].excitement)
                    guard bodySettle > 0.001 else { continue }
                    let bodyTidal = tidal * bodySettle
                    let prev = ordered[(p - 1 + m) % m]
                    let next = ordered[(p + 1) % m]

                    let gapBack = wrapPos(cur.angle - prev.angle)
                    let gapFwd = wrapPos(next.angle - cur.angle)
                    var aShepherd = 1.2 * bodyTidal * cur.r * (gapFwd - gapBack)

                    let safeAngleFwd = (bodies[cur.idx].radius + bodies[next.idx].radius + 20.0) / max(cur.r, 40.0)
                    let safeAngleBack = (bodies[cur.idx].radius + bodies[prev.idx].radius + 20.0) / max(cur.r, 40.0)
                    if gapFwd < safeAngleFwd {
                        aShepherd -= 4.0 * bodyTidal * cur.r * (safeAngleFwd - gapFwd)
                    }
                    if gapBack < safeAngleBack {
                        aShepherd += 4.0 * bodyTidal * cur.r * (safeAngleBack - gapBack)
                    }

                    aShepherd = min(max(aShepherd, -320.0), 320.0)
                    acc[cur.idx].dx += aShepherd * cur.tx
                    acc[cur.idx].dy += aShepherd * cur.ty
                }
            }
        }
    }

    // MARK: Slingshot Forces (Fixed Gravity Wells + Harmonic Off-Screen Return)

    private func applySlingshotForces(
        into acc: inout [CGVector],
        positions: [CGPoint],
        bounds: CGRect
    ) {
        let defaultHome = CGPoint(x: bounds.midX, y: bounds.midY)
        for idx in bodies.indices {
            let body = bodies[idx]
            if body.isDisrupted || body.isDragging || body.isLocked || body.isStagedInSlingshot { continue }
            let pos = positions[idx]
            let vel = body.velocity

            if body.isPrimary {
                // Firm damped spring holds each gravity well at its constellation coordinate.
                let home = body.homePosition ?? defaultHome
                acc[idx].dx += 14.0 * (home.x - pos.x) - 7.5 * vel.dx
                acc[idx].dy += 14.0 * (home.y - pos.y) - 7.5 * vel.dy
                continue
            }

            // Inside desktop bounds: pure un-damped multi-well slingshot gravity.
            let dxOut: CGFloat
            if pos.x < bounds.minX {
                dxOut = pos.x - bounds.minX
            } else if pos.x > bounds.maxX {
                dxOut = pos.x - bounds.maxX
            } else {
                dxOut = 0
            }
            let dyOut: CGFloat
            if pos.y < bounds.minY {
                dyOut = pos.y - bounds.minY
            } else if pos.y > bounds.maxY {
                dyOut = pos.y - bounds.maxY
            } else {
                dyOut = 0
            }

            let outDist = hypot(dxOut, dyOut)
            if outDist > 0 {
                // Speed-independent harmonic return well curving flung bodies back onto the desktop in ~3–5 s.
                let boost = 1.0 + min(max(CGFloat(body.offScreenTime) - 3.5, 0.0) * 0.45, 2.5)
                acc[idx].dx += (-0.68 * dxOut + 0.16 * (bounds.midX - pos.x)) * boost
                acc[idx].dy += (-0.68 * dyOut + 0.16 * (bounds.midY - pos.y)) * boost

                let spd = hypot(vel.dx, vel.dy)
                if spd > 950.0 {
                    let drag = 0.22 * (spd - 950.0) / spd
                    acc[idx].dx -= drag * vel.dx
                    acc[idx].dy -= drag * vel.dy
                }
            }
        }
    }

    // MARK: Slingshot Queue Staging Step

    private mutating func stepSlingshotStaging(dt: CGFloat, bounds: CGRect) {
        let layout = slingshotQueueSlotPositions(bounds: bounds)
        var hasReadyOrAdvancing = bodies.contains { $0.slingshotState == .ready || $0.slingshotState == .advancing }
        var hasQueued = bodies.contains {
            if case .queued = $0.slingshotState { return true }
            return false
        }
        var maxQueuedSlot = bodies.compactMap { body -> Int? in
            if case .queued(let s) = body.slingshotState { return s }
            return nil
        }.max() ?? -1
        var dockedAny = false

        for idx in bodies.indices {
            let state = bodies[idx].slingshotState
            guard state != .free else { continue }
            if bodies[idx].isDragging || bodies[idx].isLocked {
                bodies[idx].velocity = .zero
                bodies[idx].acceleration = .zero
                bodies[idx].offScreenTime = 0
                continue
            }

            let target: CGPoint
            let maxSpeed: CGFloat
            let response: CGFloat
            let snapDist: CGFloat
            var promoteToReady = false
            var dockReturning = false

            switch state {
            case .advancing:
                target = layout.launchPoint
                maxSpeed = StarPhysicsTuning.slingshotAdvanceMaxSpeed
                response = StarPhysicsTuning.slingshotAdvanceResponse
                snapDist = 1.5
                promoteToReady = true
            case .ready:
                target = layout.launchPoint
                maxSpeed = 380.0
                response = 10.0
                snapDist = 1.0
            case .queued:
                target = layout.slots[bodies[idx].id] ?? bodies[idx].position
                maxSpeed = StarPhysicsTuning.slingshotQueueShiftMaxSpeed
                response = StarPhysicsTuning.slingshotQueueShiftResponse
                snapDist = 1.0
            case .returning:
                let shouldSeatReady = !hasReadyOrAdvancing && !hasQueued
                target = shouldSeatReady ? layout.launchPoint : layout.nextTailSlot
                maxSpeed = StarPhysicsTuning.slingshotReturnMaxSpeed
                response = StarPhysicsTuning.slingshotReturnResponse
                snapDist = 4.0
                dockReturning = true
            case .free:
                continue
            }

            let dx = target.x - bodies[idx].position.x
            let dy = target.y - bodies[idx].position.y
            let dist = hypot(dx, dy)
            if dist <= snapDist {
                bodies[idx].position = target
                if promoteToReady {
                    bodies[idx].slingshotState = .ready
                } else if dockReturning {
                    bodies[idx].flightTime = 0
                    bodies[idx].flightDistancePt = 0
                    bodies[idx].hasLeftScreen = false
                    bodies[idx].returnedToScreenTime = 0
                    if !hasReadyOrAdvancing && !hasQueued {
                        bodies[idx].slingshotState = .ready
                        hasReadyOrAdvancing = true
                    } else {
                        maxQueuedSlot += 1
                        bodies[idx].slingshotState = .queued(maxQueuedSlot)
                        hasQueued = true
                    }
                    dockedAny = true
                }
            } else {
                let minSpeed: CGFloat = dockReturning ? 90.0 : (promoteToReady ? 28.0 : 24.0)
                let speed = min(maxSpeed, max(minSpeed, dist * response))
                let stepLen = min(dist, speed * dt)
                bodies[idx].position.x += (dx / dist) * stepLen
                bodies[idx].position.y += (dy / dist) * stepLen
            }
            bodies[idx].velocity = .zero
            bodies[idx].acceleration = .zero
            bodies[idx].offScreenTime = 0
            if !bodies[idx].trail.isEmpty {
                bodies[idx].trail.removeAll(keepingCapacity: true)
                trailRevision &+= 1
            }
        }
        if dockedAny {
            normalizeSlingshotQueue()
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

        let isSlingshot = clampedSettings.slingshotModeEnabled
        let explosionsEnabled = clampedSettings.collisionExplosionsEnabled
        if !explosionsEnabled {
            let hasActiveEffects = !debris.isEmpty
                || !shockwaves.isEmpty
                || !plasmaClouds.isEmpty
                || !plasmaBridges.isEmpty
                || !jets.isEmpty
                || bodies.contains(where: { $0.isDisrupted || $0.tidalStress > 0 || $0.tidalDamage > 0 })
            if hasActiveEffects {
                clearDisruptionsAndExplosions(bounds: bounds)
            }
        }
        if isSlingshot {
            stepSlingshotStaging(dt: clampedDt, bounds: bounds)
        }
        let gravityScale = CGFloat(clampedSettings.gravityScale)
        let tidal = CGFloat(clampedSettings.tidalCircularization)
        let wallE = tidal > 0.001 ? StarPhysicsTuning.dampedWallRestitution : StarPhysicsTuning.wallRestitution
        let collisionE = isSlingshot
            ? StarPhysicsTuning.slingshotCollisionRestitution
            : (tidal > 0.001 ? StarPhysicsTuning.stabilizedCollisionRestitution : StarPhysicsTuning.collisionRestitution)
        let substeps = isSlingshot ? 2 : max(1, StarPhysicsTuning.substeps)
        let subDt = clampedDt / CGFloat(substeps)

        var positions = [CGPoint](repeating: .zero, count: bodies.count)
        for idx in bodies.indices { positions[idx] = bodies[idx].position }
        var acc = computeAccelerations(positions: positions, gravityScale: gravityScale, slingshotMode: isSlingshot)
        if isSlingshot {
            applySlingshotForces(into: &acc, positions: positions, bounds: bounds)
        } else {
            applyStabilizationForces(into: &acc, positions: positions, bounds: bounds, gravityScale: gravityScale, tidal: tidal)
        }

        for _ in 0..<substeps {
            // 1. Half-kick velocity + full-step drift position
            for idx in bodies.indices {
                if isSlingshot && bodies[idx].isStagedInSlingshot {
                    bodies[idx].velocity = .zero
                    continue
                }
                guard !bodies[idx].isDisrupted && !bodies[idx].isDragging && !bodies[idx].isLocked else {
                    bodies[idx].velocity = .zero
                    continue
                }
                bodies[idx].velocity.dx += 0.5 * acc[idx].dx * subDt
                bodies[idx].velocity.dy += 0.5 * acc[idx].dy * subDt
                let stepDx = bodies[idx].velocity.dx * subDt
                let stepDy = bodies[idx].velocity.dy * subDt
                bodies[idx].position.x += stepDx
                bodies[idx].position.y += stepDy
                if isSlingshot && !bodies[idx].isPrimary {
                    bodies[idx].flightDistancePt += hypot(stepDx, stepDy)
                }
            }

            // 2. Recompute pairwise isolated Newtonian accelerations + active mode forces at new positions
            for idx in bodies.indices { positions[idx] = bodies[idx].position }
            acc = computeAccelerations(positions: positions, gravityScale: gravityScale, slingshotMode: isSlingshot)
            if isSlingshot {
                applySlingshotForces(into: &acc, positions: positions, bounds: bounds)
            } else {
                applyStabilizationForces(into: &acc, positions: positions, bounds: bounds, gravityScale: gravityScale, tidal: tidal)
            }

            // 3. Second half-kick velocity
            for idx in bodies.indices {
                if isSlingshot && bodies[idx].isStagedInSlingshot {
                    bodies[idx].acceleration = .zero
                    continue
                }
                guard !bodies[idx].isDisrupted && !bodies[idx].isDragging && !bodies[idx].isLocked else {
                    bodies[idx].acceleration = .zero
                    continue
                }
                bodies[idx].velocity.dx += 0.5 * acc[idx].dx * subDt
                bodies[idx].velocity.dy += 0.5 * acc[idx].dy * subDt
                bodies[idx].acceleration = acc[idx]
                bodies[idx].velocity = clampVector(bodies[idx].velocity, maxMagnitude: StarPhysicsTuning.maxSpeed)
            }

            // 4. Momentum-conserving elastic collisions strictly within the same star system
            resolvePairwiseCollisions(
                restitution: collisionE,
                slingshotMode: isSlingshot,
                tidal: tidal,
                explosionsEnabled: explosionsEnabled
            )

            // 5. Desktop boundary guard (skips projectiles in Slingshot Mode so they fly off-screen)
            resolveWallBounds(bounds: bounds, restitution: wallE, skipProjectiles: isSlingshot, tidal: tidal)
            if isSlingshot {
                // Extreme-distance safety guard only (never hit in normal play)
                for idx in bodies.indices where !bodies[idx].isPrimary && !bodies[idx].isStagedInSlingshot && !bodies[idx].isDragging && !bodies[idx].isLocked {
                    let p = bodies[idx].position
                    let maxOff: CGFloat = 2600.0
                    let cMinX = bounds.minX - maxOff
                    let cMaxX = bounds.maxX + maxOff
                    let cMinY = bounds.minY - maxOff
                    let cMaxY = bounds.maxY + maxOff
                    if p.x < cMinX || p.x > cMaxX || p.y < cMinY || p.y > cMaxY {
                        bodies[idx].position.x = min(max(p.x, cMinX), cMaxX)
                        bodies[idx].position.y = min(max(p.y, cMinY), cMaxY)
                    }
                }
            }
            for idx in bodies.indices { positions[idx] = bodies[idx].position }
        }

        // Decay dynamic excitement once per step and refresh orbital lane when free flight begins settling.
        if !isSlingshot {
            if tidal > 0.001 && explosionsEnabled {
                updateTidalStressAndDisruption(dt: clampedDt, bounds: bounds, tidal: tidal)
            }
            stepDebrisAndShockwaves(dt: clampedDt, bounds: bounds, gravityScale: gravityScale)

            let decayStep = StarPhysicsTuning.excitementDecayRate * clampedDt
            for idx in bodies.indices where !bodies[idx].isDisrupted && !bodies[idx].isDragging && !bodies[idx].isLocked {
                if bodies[idx].excitement > 0 {
                    bodies[idx].excitement = max(0, bodies[idx].excitement - decayStep)
                }
                if bodies[idx].needsOrbitLaneRefresh
                    && !bodies[idx].isPrimary
                    && bodies[idx].excitement < StarPhysicsTuning.freeFlightExcitementThreshold {
                    adoptOrbitalLane(forBodyIndex: idx)
                    bodies[idx].needsOrbitLaneRefresh = false
                }
            }
        }

        // Update off-screen dwell timer & luminous orbital trails
        let maxTrail = clampedSettings.orbitTrailLength
        var trailsDirty = false
        for idx in bodies.indices {
            if isSlingshot && bodies[idx].isStagedInSlingshot {
                bodies[idx].offScreenTime = 0
                if !bodies[idx].trail.isEmpty {
                    bodies[idx].trail.removeAll(keepingCapacity: true)
                    trailsDirty = true
                }
                continue
            }

            if isSlingshot && !bodies[idx].isPrimary && !bodies[idx].isDragging && !bodies[idx].isLocked {
                bodies[idx].flightTime += TimeInterval(clampedDt)
                let pos = bodies[idx].position
                if bounds.contains(pos) {
                    bodies[idx].offScreenTime = 0
                    if bodies[idx].hasLeftScreen {
                        bodies[idx].returnedToScreenTime += TimeInterval(clampedDt)
                    }
                } else {
                    bodies[idx].hasLeftScreen = true
                    bodies[idx].offScreenTime += TimeInterval(clampedDt)
                    bodies[idx].returnedToScreenTime = 0
                }

                let returnedAfterFlyby = bodies[idx].hasLeftScreen
                    && bounds.insetBy(dx: 24, dy: 24).contains(pos)
                    && bodies[idx].returnedToScreenTime >= 0.35
                let orbitingTooLong = !bodies[idx].hasLeftScreen && bodies[idx].flightTime >= 5.0
                let stalledInArena = bodies[idx].flightTime >= 1.8 && bodies[idx].speed < 95.0
                let safetyTimeout = bodies[idx].flightTime >= 11.0
                if returnedAfterFlyby || orbitingTooLong || stalledInArena || safetyTimeout {
                    bodies[idx].slingshotState = .returning
                    bodies[idx].velocity = .zero
                    bodies[idx].acceleration = .zero
                    bodies[idx].offScreenTime = 0
                    bodies[idx].returnedToScreenTime = 0
                    continue
                }
            } else {
                bodies[idx].offScreenTime = 0
            }

            if bodies[idx].isDragging || bodies[idx].isDisrupted {
                if !bodies[idx].trail.isEmpty {
                    bodies[idx].trail.removeAll(keepingCapacity: true)
                    trailsDirty = true
                }
                continue
            }
            let pos = bodies[idx].position
            if let last = bodies[idx].trail.last {
                if hypot(pos.x - last.x, pos.y - last.y) >= StarPhysicsTuning.trailSampleDistance {
                    bodies[idx].trail.append(pos)
                    trailsDirty = true
                }
            } else {
                bodies[idx].trail.append(pos)
                trailsDirty = true
            }
            if bodies[idx].trail.count > maxTrail {
                bodies[idx].trail.removeFirst(bodies[idx].trail.count - maxTrail)
                trailsDirty = true
            }
        }
        if trailsDirty {
            trailRevision &+= 1
        }
    }

    private mutating func resolvePairwiseCollisions(
        restitution e: CGFloat,
        slingshotMode: Bool = false,
        tidal: CGFloat = 0,
        explosionsEnabled: Bool = true
    ) {
        let count = bodies.count
        guard count > 1 else { return }

        for i in 0..<(count - 1) {
            if bodies[i].isDisrupted || (slingshotMode && bodies[i].isStagedInSlingshot) { continue }
            for j in (i + 1)..<count {
                if bodies[j].isDisrupted || (slingshotMode && bodies[j].isStagedInSlingshot) { continue }
                // Distinct star systems never collide.
                if bodies[i].systemID != bodies[j].systemID { continue }

                var a = bodies[i]
                var b = bodies[j]
                let invA = a.inverseMass
                let invB = b.inverseMass
                let invSum = invA + invB
                guard invSum > 0 else { continue }

                // Between two satellites in normal tidal mode, use softened rawMass for impulse exchange
                // so hierarchical orbital mass scaling doesn't make light planets bounce off dead weight.
                let useRawSatMass = !slingshotMode && tidal > 0.001 && !a.isPrimary && !b.isPrimary
                let impInvA: CGFloat = useRawSatMass
                    ? ((a.isDragging || a.isLocked) ? 0 : 1.0 / sqrt(max(a.rawMass, 0.25)))
                    : invA
                let impInvB: CGFloat = useRawSatMass
                    ? ((b.isDragging || b.isLocked) ? 0 : 1.0 / sqrt(max(b.rawMass, 0.25)))
                    : invB
                let impInvSum = impInvA + impInvB
                guard impInvSum > 0 else { continue }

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

                // Exact 2D momentum-conserving elastic impulse along contact normal.
                // Use pointerVelocity for dragged bodies so cue-ball strikes transfer real momentum.
                let vA = a.isDragging ? a.pointerVelocity : a.velocity
                let vB = b.isDragging ? b.pointerVelocity : b.velocity
                let rvx = vB.dx - vA.dx
                let rvy = vB.dy - vA.dy
                let velAlongNormal = rvx * normal.dx + rvy * normal.dy
                var shatterTargetIdx: Int?
                var shatterAttractorPos: CGPoint?
                if velAlongNormal < 0 {
                    var pairE = e
                    let impactSpeed = -velAlongNormal
                    if !slingshotMode && tidal > 0.001 {
                        let pairExciteBefore = max(a.isDragging ? 1.0 : a.excitement, b.isDragging ? 1.0 : b.excitement)
                        var wakeLevel: CGFloat = 0
                        if impactSpeed >= StarPhysicsTuning.collisionWakeSpeedThreshold {
                            wakeLevel = min(
                                StarPhysicsTuning.collisionMaxExcitement,
                                0.38 + (impactSpeed - StarPhysicsTuning.collisionWakeSpeedThreshold) / 340.0
                            )
                        }
                        if pairExciteBefore > 0.15 {
                            wakeLevel = max(wakeLevel, pairExciteBefore * 0.85)
                        }
                        if wakeLevel > 0 {
                            if !a.isDragging && !a.isLocked {
                                let capA: CGFloat = (a.isPrimary && !b.isPrimary) ? 0.60 : StarPhysicsTuning.collisionMaxExcitement
                                a.excitement = max(a.excitement, min(wakeLevel, capA))
                                if !a.isPrimary && a.excitement >= StarPhysicsTuning.freeFlightExcitementThreshold {
                                    a.needsOrbitLaneRefresh = true
                                }
                            }
                            if !b.isDragging && !b.isLocked {
                                let capB: CGFloat = (b.isPrimary && !a.isPrimary) ? 0.60 : StarPhysicsTuning.collisionMaxExcitement
                                b.excitement = max(b.excitement, min(wakeLevel, capB))
                                if !b.isPrimary && b.excitement >= StarPhysicsTuning.freeFlightExcitementThreshold {
                                    b.needsOrbitLaneRefresh = true
                                }
                            }
                        }
                        let pairExciteAfter = max(a.isDragging ? 1.0 : a.excitement, b.isDragging ? 1.0 : b.excitement)
                        let bounceBlend = min(max(pairExciteAfter / StarPhysicsTuning.freeFlightExcitementThreshold, 0.0), 1.0)
                        pairE = e + (StarPhysicsTuning.activeCollisionRestitution - e) * bounceBlend

                        if explosionsEnabled && impactSpeed >= StarPhysicsTuning.sparkImpactSpeedThreshold {
                            let mid = CGPoint(
                                x: a.position.x + normal.dx * a.radius,
                                y: a.position.y + normal.dy * a.radius
                            )
                            let sparkAccent = a.rawMass <= b.rawMass ? a.accentHex : b.accentHex
                            spawnImpactSparksAndWave(
                                at: mid,
                                normal: normal,
                                impactSpeed: impactSpeed,
                                systemID: a.systemID,
                                accentHex: sparkAccent
                            )
                        }

                        if explosionsEnabled && impactSpeed >= StarPhysicsTuning.shatterImpactSpeedThreshold {
                            let aCanShatter = !a.isPrimary && !a.isDragging && !a.isLocked
                            let bCanShatter = !b.isPrimary && !b.isDragging && !b.isLocked
                            if a.isPrimary && bCanShatter {
                                shatterTargetIdx = j
                                shatterAttractorPos = a.position
                            } else if b.isPrimary && aCanShatter {
                                shatterTargetIdx = i
                                shatterAttractorPos = b.position
                            } else if aCanShatter && bCanShatter {
                                if a.rawMass <= b.rawMass {
                                    shatterTargetIdx = i
                                    shatterAttractorPos = b.position
                                } else {
                                    shatterTargetIdx = j
                                    shatterAttractorPos = a.position
                                }
                            } else if aCanShatter {
                                shatterTargetIdx = i
                                shatterAttractorPos = b.position
                            } else if bCanShatter {
                                shatterTargetIdx = j
                                shatterAttractorPos = a.position
                            }
                        }
                    }

                    let impulseMag = -(1.0 + pairE) * velAlongNormal / impInvSum
                    let ix = impulseMag * normal.dx
                    let iy = impulseMag * normal.dy
                    if !a.isDragging && !a.isLocked {
                        a.velocity.dx -= ix * impInvA
                        a.velocity.dy -= iy * impInvA
                    }
                    if !b.isDragging && !b.isLocked {
                        b.velocity.dx += ix * impInvB
                        b.velocity.dy += iy * impInvB
                    }
                }

                bodies[i] = a
                bodies[j] = b
                if let shatterIdx = shatterTargetIdx {
                    disruptBody(at: shatterIdx, attractorPos: shatterAttractorPos, isTidal: false)
                }
            }
        }
    }

    // MARK: Roche Limit Tidal Disruption, Debris Streams & Re-Accretion

    /// Effective Roche disruption radius around `attractor` for `target`, or `nil` when not eligible.
    static func rocheRadius(attractor: StarBody, target: StarBody) -> CGFloat? {
        guard !target.isPrimary,
              !attractor.isDisrupted,
              attractor.systemID == target.systemID,
              (attractor.isPrimary || attractor.rawMass >= target.rawMass * 4.0) else {
            return nil
        }
        let classBoost: CGFloat
        switch attractor.celestialType {
        case .blackHole, .wormhole: classBoost = 1.28
        case .neutronStar: classBoost = 1.16
        default: classBoost = 1.0
        }
        let massRatio = max(attractor.rawMass / max(target.rawMass, 0.2), 1.0)
        let factor = min(max(1.06 + 0.14 * pow(massRatio, 1.0 / 3.0), 1.18), 1.95) * classBoost
        let minContact = attractor.radius + target.radius
        return min(minContact * factor, minContact + 105.0)
    }

    /// Immediately restores any disrupted bodies to intact orbits and clears all explosion/tidal VFX.
    mutating func clearDisruptionsAndExplosions(bounds: CGRect) {
        var didRestoreTrail = false
        for idx in bodies.indices where bodies[idx].isDisrupted || bodies[idx].tidalStress > 0 || bodies[idx].tidalDamage > 0 {
            if bodies[idx].isDisrupted {
                bodies[idx].disruptionPhase = .intact
                bodies[idx].position = clampPoint(bodies[idx].position, radius: bodies[idx].radius, bounds: bounds)
                if !bodies[idx].isPrimary {
                    adoptOrbitalLane(forBodyIndex: idx)
                    bodies[idx].needsOrbitLaneRefresh = false
                }
                didRestoreTrail = true
            }
            bodies[idx].tidalStress = 0
            bodies[idx].tidalDamage = 0
        }
        debris.removeAll(keepingCapacity: true)
        shockwaves.removeAll(keepingCapacity: true)
        plasmaClouds.removeAll(keepingCapacity: true)
        plasmaBridges.removeAll(keepingCapacity: true)
        jets.removeAll(keepingCapacity: true)
        if didRestoreTrail {
            trailRevision &+= 1
        }
    }

    private mutating func appendShockwave(_ wave: StarShockwave) {
        shockwaves.append(wave)
        if shockwaves.count > StarPhysicsTuning.maxShockwaves {
            shockwaves.removeFirst(shockwaves.count - StarPhysicsTuning.maxShockwaves)
        }
    }

    private mutating func spawnImpactSparksAndWave(
        at point: CGPoint,
        normal: CGVector,
        impactSpeed: CGFloat,
        systemID: String,
        accentHex: String
    ) {
        let strength = min(max((impactSpeed - StarPhysicsTuning.sparkImpactSpeedThreshold) / 280.0, 0.25), 1.0)
        let existingSparks = debris.reduce(0) { $0 + ($1.parentID.isEmpty ? 1 : 0) }
        guard existingSparks < StarPhysicsTuning.maxTransientSparks else { return }
        let count = min(6 + Int((strength * 6.0).rounded()), StarPhysicsTuning.maxTransientSparks - existingSparks)
        let tx = -normal.dy
        let ty = normal.dx
        let baseSeed = UInt32(bitPattern: Int32(truncatingIfNeeded: Int(point.x * 13 + point.y * 29 + impactSpeed * 7)))
        for k in 0..<count {
            let side: CGFloat = (k % 2 == 0) ? 1.0 : -1.0
            let h = Double((baseSeed &+ (UInt32(truncatingIfNeeded: k) &* 2_654_435_761)) % 1000) / 1000.0
            let tanSpeed = (120.0 + CGFloat(h) * 240.0) * (0.55 + 0.65 * strength) * side
            let normSpeed = (CGFloat(h) - 0.5) * 140.0 * strength
            let maxLife: TimeInterval = 0.36 + h * 0.34
            debris.append(StarDebrisFragment(
                parentID: "",
                systemID: systemID,
                position: point,
                velocity: CGVector(dx: tx * tanSpeed + normal.dx * normSpeed, dy: ty * tanSpeed + normal.dy * normSpeed),
                radius: 1.5 + CGFloat(h) * 2.2,
                accentHex: accentHex,
                alpha: 0.95,
                heat: 1.0,
                lifetime: 0,
                maxLifetime: maxLife,
                isDust: true
            ))
        }
    }

    private mutating func updateTidalStressAndDisruption(dt: CGFloat, bounds: CGRect, tidal: CGFloat) {
        plasmaBridges.removeAll(keepingCapacity: true)
        for idx in bodies.indices {
            bodies[idx].tidalStress = 0
            if bodies[idx].isPrimary || bodies[idx].isDisrupted { continue }
            let target = bodies[idx]

            var bestAttractorIdx: Int?
            var bestRatio: CGFloat = 0
            var bestRoche: CGFloat = 0
            var bestDist: CGFloat = 0
            for aIdx in bodies.indices where aIdx != idx {
                let candidate = bodies[aIdx]
                guard let rocheR = Self.rocheRadius(attractor: candidate, target: target) else { continue }
                let dx = candidate.position.x - target.position.x
                let dy = candidate.position.y - target.position.y
                let dist = hypot(dx, dy)
                let ratio = rocheR / max(dist, 1.0)
                if ratio > bestRatio {
                    bestRatio = ratio
                    bestAttractorIdx = aIdx
                    bestRoche = rocheR
                    bestDist = dist
                }
            }

            if let aIdx = bestAttractorIdx,
               bestDist < bestRoche,
               !target.isDragging,
               !target.isLocked,
               target.excitement > 0.15 {
                let attractor = bodies[aIdx]
                let depth = min(max(1.0 - bestDist / bestRoche, 0.0), 1.0)
                bodies[idx].tidalDamage += dt * (1.8 + 4.2 * depth)
                if bestDist < (attractor.radius + target.radius) * 1.08 {
                    bodies[idx].tidalDamage = max(bodies[idx].tidalDamage, 1.0)
                }
                if bodies[idx].tidalDamage >= 1.0 {
                    disruptBody(at: idx, attractorID: attractor.id, attractorPos: attractor.position, isTidal: true)
                }
            } else {
                bodies[idx].tidalDamage = max(0, bodies[idx].tidalDamage - 2.5 * dt)
            }
        }
    }

    private mutating func disruptBody(at idx: Int, attractorID: String? = nil, attractorPos: CGPoint?, isTidal: Bool) {
        guard bodies.indices.contains(idx),
              !bodies[idx].isPrimary,
              !bodies[idx].isDisrupted else { return }
        let body = bodies[idx]
        bodies[idx].disruptionPhase = .streaming(elapsed: 0)
        bodies[idx].tidalDamage = 0
        bodies[idx].tidalStress = 0
        bodies[idx].isDragging = false
        bodies[idx].pointerVelocity = .zero
        if !bodies[idx].trail.isEmpty {
            bodies[idx].trail.removeAll(keepingCapacity: true)
            trailRevision &+= 1
        }

        // Remove any prior shards owned by this body just in case.
        debris.removeAll { $0.parentID == body.id }

        let boulderCount = 8
        let dustCount = 16
        let totalShards = boulderCount + dustCount
        let baseSeed = UInt32(bitPattern: Int32(truncatingIfNeeded: body.id.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }))
        let refAxis: CGVector
        if let attr = attractorPos {
            let dx = attr.x - body.position.x
            let dy = attr.y - body.position.y
            let d = max(hypot(dx, dy), 1.0)
            refAxis = CGVector(dx: dx / d, dy: dy / d)
        } else {
            let spd = hypot(body.velocity.dx, body.velocity.dy)
            refAxis = spd > 1.0 ? CGVector(dx: body.velocity.dx / spd, dy: body.velocity.dy / spd) : CGVector(dx: 1, dy: 0)
        }
        let tangent = CGVector(dx: -refAxis.dy, dy: refAxis.dx)

        for k in 0..<totalShards {
            let isDust = k >= boulderCount
            let frac = CGFloat(k) / CGFloat(max(totalShards - 1, 1))
            let h = CGFloat((baseSeed &+ (UInt32(truncatingIfNeeded: k) &* 2_654_435_761)) % 1000) / 1000.0
            let h2 = CGFloat((baseSeed &+ (UInt32(truncatingIfNeeded: k + 37) &* 1_597_334_677)) % 1000) / 1000.0
            let shardRadius: CGFloat = isDust ? (1.1 + h * 1.2) : (2.6 + h * 2.8)
            let spreadScale: CGFloat = isDust ? 1.28 : 1.0
            let pos: CGPoint
            let vel: CGVector
            if isTidal {
                // Stretch fragments along the tidal axis with differential shear so they arc around the star.
                let signed = (frac - 0.5) * 2.0
                let radialOff = signed * body.radius * (0.9 + 0.65 * h2) * spreadScale
                let tangOff = (h - 0.5) * body.radius * 0.60 * spreadScale
                pos = CGPoint(
                    x: body.position.x + refAxis.dx * radialOff + tangent.dx * tangOff,
                    y: body.position.y + refAxis.dy * radialOff + tangent.dy * tangOff
                )
                let shearTang = signed * (145.0 + 115.0 * h) * (isDust ? 1.15 : 1.0)
                let radialKick = signed * (60.0 + 60.0 * h2) * (isDust ? 1.20 : 1.0)
                vel = CGVector(
                    dx: body.velocity.dx * 0.80 + tangent.dx * shearTang + refAxis.dx * radialKick,
                    dy: body.velocity.dy * 0.80 + tangent.dy * shearTang + refAxis.dy * radialKick
                )
            } else {
                let angle = (2.0 * .pi * CGFloat(k) / CGFloat(totalShards)) + (h - 0.5) * 0.34
                let speed = (isDust ? 140.0 : 105.0) + h2 * (isDust ? 220.0 : 175.0)
                let offset = body.radius * (0.18 + 0.52 * h)
                pos = CGPoint(
                    x: body.position.x + cos(angle) * offset,
                    y: body.position.y + sin(angle) * offset
                )
                vel = CGVector(
                    dx: body.velocity.dx * 0.65 + cos(angle) * speed,
                    dy: body.velocity.dy * 0.65 + sin(angle) * speed
                )
            }
            let spinSign: CGFloat = (k % 2 == 0) ? 1.0 : -1.0
            let spinRate: CGFloat = isDust ? 0 : spinSign * (2.5 + h * 5.0)
            let shapeSeed = baseSeed &+ (UInt32(truncatingIfNeeded: k + 1) &* 747_796_405)
            debris.append(StarDebrisFragment(
                parentID: body.id,
                systemID: body.systemID,
                position: pos,
                velocity: vel,
                radius: shardRadius,
                accentHex: body.accentHex,
                alpha: isDust ? 0.76 : 0.96,
                heat: 1.0,
                lifetime: 0,
                maxLifetime: StarPhysicsTuning.disruptionStreamDuration + StarPhysicsTuning.disruptionAccreteDuration,
                isDust: isDust,
                trail: [],
                spinAngle: h2 * .pi * 2.0,
                spinRate: spinRate,
                shapeSeed: shapeSeed
            ))
        }
    }

    private mutating func appendPlasmaCloud(_ cloud: StarPlasmaCloud) {
        plasmaClouds.append(cloud)
        if plasmaClouds.count > StarPhysicsTuning.maxPlasmaClouds {
            plasmaClouds.removeFirst(plasmaClouds.count - StarPhysicsTuning.maxPlasmaClouds)
        }
    }

    private mutating func stepDebrisAndShockwaves(dt: CGFloat, bounds: CGRect, gravityScale: CGFloat) {
        let dtDouble = TimeInterval(dt)
        effectClock += dtDouble
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0)
        let soft = StarPhysicsTuning.activeSofteningFactor

        // 0. Step expanding soft plasma clouds & core flashes.
        if !plasmaClouds.isEmpty {
            var idx = plasmaClouds.count - 1
            while idx >= 0 {
                plasmaClouds[idx].lifetime += dtDouble
                if plasmaClouds[idx].lifetime >= plasmaClouds[idx].maxLifetime {
                    plasmaClouds.remove(at: idx)
                    idx -= 1
                    continue
                }
                let lifeFrac = CGFloat(plasmaClouds[idx].lifetime / max(plasmaClouds[idx].maxLifetime, 0.01))
                let easeOut = 1.0 - (1.0 - lifeFrac) * (1.0 - lifeFrac)
                plasmaClouds[idx].center.x += plasmaClouds[idx].velocity.dx * dt
                plasmaClouds[idx].center.y += plasmaClouds[idx].velocity.dy * dt
                plasmaClouds[idx].velocity.dx *= exp(-1.2 * dt)
                plasmaClouds[idx].velocity.dy *= exp(-1.2 * dt)
                plasmaClouds[idx].rotation += plasmaClouds[idx].rotationSpeed * dt
                let startR = plasmaClouds[idx].maxRadius * (plasmaClouds[idx].isFlash ? 0.32 : 0.24)
                plasmaClouds[idx].radius = startR + (plasmaClouds[idx].maxRadius - startR) * easeOut
                let fade = max(0, (1.0 - lifeFrac) * (1.0 - lifeFrac * 0.5))
                plasmaClouds[idx].alpha = plasmaClouds[idx].peakAlpha * fade
                plasmaClouds[idx].heat = max(0, 1.0 - lifeFrac * 1.1)
                idx -= 1
            }
        }

        // 0b. Step polar relativistic jets anchored to live attractor positions.
        if !jets.isEmpty {
            var idx = jets.count - 1
            while idx >= 0 {
                let aID = jets[idx].attractorID
                guard let attractor = bodies.first(where: { $0.id == aID && !$0.isDisrupted }) else {
                    jets.remove(at: idx)
                    idx -= 1
                    continue
                }
                jets[idx].elapsed += dtDouble
                if jets[idx].elapsed >= jets[idx].duration {
                    jets.remove(at: idx)
                    idx -= 1
                    continue
                }
                jets[idx].origin = attractor.position
                let e = jets[idx].elapsed
                let d = jets[idx].duration
                let attack = min(max(CGFloat(e / 0.45), 0.0), 1.0)
                let fade = min(max(CGFloat((d - e) / 1.8), 0.0), 1.0)
                jets[idx].intensity = attack * attack * (3.0 - 2.0 * attack) * fade
                let grow = min(max(CGFloat(e / 0.85), 0.0), 1.0)
                let growEase = 1.0 - (1.0 - grow) * (1.0 - grow)
                jets[idx].length = attractor.radius * 1.1 + (jets[idx].maxLength - attractor.radius * 1.1) * growEase
                idx -= 1
            }
        }

        // 1. Expand and fade shockwave rings.
        if !shockwaves.isEmpty {
            var idx = shockwaves.count - 1
            while idx >= 0 {
                let targetR = shockwaves[idx].maxRadius
                let curR = shockwaves[idx].radius
                if shockwaves[idx].isImplosion {
                    shockwaves[idx].radius = max(0, curR - max(targetR * 1.9, 60.0) * dt)
                } else {
                    shockwaves[idx].radius += (targetR - curR) * (1.0 - exp(-5.8 * dt)) + 32.0 * dt
                }
                shockwaves[idx].alpha -= dt * 1.75
                if shockwaves[idx].alpha <= 0.01 {
                    shockwaves.remove(at: idx)
                }
                idx -= 1
            }
        }

        // Collect intact primaries per system for debris gravity.
        var primariesBySystem: [String: [StarBody]] = [:]
        for b in bodies where b.isPrimary && !b.isDisrupted {
            primariesBySystem[b.systemID, default: []].append(b)
        }

        // 2. Step transient sparks (parentID.isEmpty).
        if !debris.isEmpty {
            var idx = debris.count - 1
            while idx >= 0 {
                if !debris[idx].parentID.isEmpty {
                    idx -= 1
                    continue
                }
                debris[idx].lifetime += dtDouble
                if debris[idx].lifetime >= debris[idx].maxLifetime {
                    debris.remove(at: idx)
                    idx -= 1
                    continue
                }
                var vx = debris[idx].velocity.dx
                var vy = debris[idx].velocity.dy
                var px = debris[idx].position.x
                var py = debris[idx].position.y
                if let stars = primariesBySystem[debris[idx].systemID] {
                    for s in stars {
                        let dx = s.position.x - px
                        let dy = s.position.y - py
                        let eps = soft * s.radius
                        let distSq = dx * dx + dy * dy + eps * eps
                        let dist = sqrt(distSq)
                        let invDist3 = 1.0 / (distSq * dist)
                        vx += gEff * s.mass * 0.45 * dx * invDist3 * dt
                        vy += gEff * s.mass * 0.45 * dy * invDist3 * dt
                    }
                }
                let drag = exp(-1.6 * dt)
                vx *= drag
                vy *= drag
                px += vx * dt
                py += vy * dt
                let lifeFrac = CGFloat(debris[idx].lifetime / max(debris[idx].maxLifetime, 0.01))
                debris[idx].position = CGPoint(x: px, y: py)
                debris[idx].velocity = CGVector(dx: vx, dy: vy)
                debris[idx].alpha = max(0, 1.0 - lifeFrac * lifeFrac)
                debris[idx].heat = max(0, 1.0 - lifeFrac * 1.15)
                idx -= 1
            }
        }

        // 3. Step disrupted bodies & their orbital debris streams.
        let systemByID = Dictionary(uniqueKeysWithValues: systems.map { ($0.id, $0) })
        for bIdx in bodies.indices where bodies[bIdx].isDisrupted {
            let bodyID = bodies[bIdx].id
            let sysID = bodies[bIdx].systemID
            let stars = primariesBySystem[sysID] ?? []
            let region = systemByID[sysID]
            let phase = bodies[bIdx].disruptionPhase

            switch phase {
            case .intact:
                continue

            case .streaming(let elapsed):
                let substeps = 1
                let subDt = dt / CGFloat(substeps)
                var sumX: CGFloat = 0
                var sumY: CGFloat = 0
                var sumVx: CGFloat = 0
                var sumVy: CGFloat = 0
                var shardCount: CGFloat = 0
                for sIdx in debris.indices where debris[sIdx].parentID == bodyID {
                    var px = debris[sIdx].position.x
                    var py = debris[sIdx].position.y
                    var vx = debris[sIdx].velocity.dx
                    var vy = debris[sIdx].velocity.dy
                    for _ in 0..<substeps {
                        var ax: CGFloat = 0
                        var ay: CGFloat = 0
                        for s in stars {
                            let dx = s.position.x - px
                            let dy = s.position.y - py
                            let eps = soft * (s.radius + debris[sIdx].radius)
                            let distSq = dx * dx + dy * dy + eps * eps
                            let dist = sqrt(distSq)
                            let invDist3 = 1.0 / (distSq * dist)
                            ax += gEff * s.mass * dx * invDist3
                            ay += gEff * s.mass * dy * invDist3
                        }
                        if let reg = region {
                            let rx = reg.center.x - px
                            let ry = reg.center.y - py
                            let u = hypot(rx / max(reg.radiusX, 40.0), ry / max(reg.radiusY, 40.0))
                            if u > 0.92 {
                                let pull = 280.0 * min((u - 0.92) / 0.12, 2.5)
                                let d = max(hypot(rx, ry), 1.0)
                                ax += pull * (rx / d)
                                ay += pull * (ry / d)
                            }
                        } else if !bounds.contains(CGPoint(x: px, y: py)) {
                            ax += 0.9 * (bounds.midX - px)
                            ay += 0.9 * (bounds.midY - py)
                        }
                        vx += ax * subDt
                        vy += ay * subDt
                        let vClamped = clampVector(CGVector(dx: vx, dy: vy), maxMagnitude: 980.0)
                        vx = vClamped.dx
                        vy = vClamped.dy
                        px += vx * subDt
                        py += vy * subDt
                    }
                    let heat = max(0.12, debris[sIdx].heat - dt * 0.34)
                    let nextPos = CGPoint(x: px, y: py)
                    debris[sIdx].position = nextPos
                    debris[sIdx].velocity = CGVector(dx: vx, dy: vy)
                    debris[sIdx].heat = heat
                    debris[sIdx].alpha = debris[sIdx].isDust ? 0.76 : 0.96
                    debris[sIdx].lifetime += dtDouble
                    sumX += px
                    sumY += py
                    sumVx += vx
                    sumVy += vy
                    shardCount += 1
                }
                if shardCount > 0 {
                    bodies[bIdx].position = CGPoint(x: sumX / shardCount, y: sumY / shardCount)
                    bodies[bIdx].velocity = CGVector(dx: sumVx / shardCount, dy: sumVy / shardCount)
                }

                let nextElapsed = elapsed + dtDouble
                if nextElapsed >= StarPhysicsTuning.disruptionStreamDuration {
                    let targetPos = computeReaccretionTarget(forBodyIndex: bIdx, bounds: bounds, region: region, stars: stars)
                    bodies[bIdx].disruptionPhase = .accreting(elapsed: 0, targetPos: targetPos)
                } else {
                    bodies[bIdx].disruptionPhase = .streaming(elapsed: nextElapsed)
                }

            case .accreting(let elapsed, let targetPos):
                let nextElapsed = elapsed + dtDouble
                let dur = max(StarPhysicsTuning.disruptionAccreteDuration, 0.01)
                let p = min(CGFloat(elapsed / dur), 1.0)
                let kSpring: CGFloat = 14.0 + 56.0 * p * p
                let cDamp: CGFloat = 6.0 + 9.0 * p
                let swirlFactor: CGFloat = 5.5 * (1.0 - p)

                // Corotate the accretion core along its orbital ring so neighboring satellites never overtake it.
                var nextTargetPos = targetPos
                var targetVel = CGVector.zero
                if !stars.isEmpty {
                    var mSum: CGFloat = 0
                    var bx: CGFloat = 0
                    var by: CGFloat = 0
                    var rSum: CGFloat = 0
                    for s in stars {
                        let m = max(s.mass, 0.01)
                        mSum += m
                        bx += m * s.position.x
                        by += m * s.position.y
                        rSum += s.radius
                    }
                    let bCenter = mSum > 0 ? CGPoint(x: bx / mSum, y: by / mSum) : stars[0].position
                    let avgCoreR = rSum / CGFloat(stars.count)
                    var coreOrbitRSum: CGFloat = 0
                    for s in stars { coreOrbitRSum += hypot(s.position.x - bCenter.x, s.position.y - bCenter.y) }
                    let avgCoreOrbitR = stars.count >= 2 ? (coreOrbitRSum / CGFloat(stars.count)) : 0
                    let rdx = targetPos.x - bCenter.x
                    let rdy = targetPos.y - bCenter.y
                    let curR = max(hypot(rdx, rdy), 20.0)
                    let vCirc = Self.computeCircumbinaryCircularSpeed(
                        coreCount: stars.count,
                        coreTotalMass: mSum,
                        coreRadius: avgCoreOrbitR,
                        orbitRadius: curR,
                        avgCoreRadius: avgCoreR,
                        bodyRadius: bodies[bIdx].radius,
                        gravityScale: gravityScale
                    )
                    let omega = vCirc / max(curR, 20.0)
                    let nextAngle = atan2(rdy, rdx) + omega * dt
                    let orbPos = CGPoint(x: bCenter.x + cos(nextAngle) * curR, y: bCenter.y + sin(nextAngle) * curR)
                    nextTargetPos = clampPoint(orbPos, radius: bodies[bIdx].radius, bounds: bounds)
                    let tx = -sin(nextAngle)
                    let ty = cos(nextAngle)
                    targetVel = CGVector(dx: tx * vCirc, dy: ty * vCirc)
                }

                for sIdx in debris.indices where debris[sIdx].parentID == bodyID {
                    let dx = nextTargetPos.x - debris[sIdx].position.x
                    let dy = nextTargetPos.y - debris[sIdx].position.y
                    let dist = max(hypot(dx, dy), 1.0)
                    let tx = -dy / dist
                    let ty = dx / dist
                    let relVx = debris[sIdx].velocity.dx - targetVel.dx
                    let relVy = debris[sIdx].velocity.dy - targetVel.dy
                    let ax = kSpring * dx - cDamp * relVx + swirlFactor * tx * min(dist, 120.0) * 0.4
                    let ay = kSpring * dy - cDamp * relVy + swirlFactor * ty * min(dist, 120.0) * 0.4
                    debris[sIdx].velocity.dx += ax * dt
                    debris[sIdx].velocity.dy += ay * dt
                    debris[sIdx].position.x += debris[sIdx].velocity.dx * dt
                    debris[sIdx].position.y += debris[sIdx].velocity.dy * dt
                    debris[sIdx].heat = min(0.92, 0.15 + p * 0.77)
                    let baseAlpha: CGFloat = debris[sIdx].isDust ? 0.72 : 0.96
                    debris[sIdx].alpha = max(0.25, baseAlpha * (1.0 - 0.50 * p * p))
                    debris[sIdx].lifetime += dtDouble
                }
                bodies[bIdx].position = nextTargetPos
                bodies[bIdx].velocity = targetVel

                if nextElapsed >= StarPhysicsTuning.disruptionAccreteDuration {
                    debris.removeAll { $0.parentID == bodyID }
                    bodies[bIdx].disruptionPhase = .intact
                    bodies[bIdx].tidalStress = 0
                    bodies[bIdx].tidalDamage = 0
                    bodies[bIdx].position = nextTargetPos
                    adoptOrbitalLane(forBodyIndex: bIdx)
                    bodies[bIdx].needsOrbitLaneRefresh = false
                    bodies[bIdx].excitement = 0.25
                    bodies[bIdx].velocity = targetVel
                    bodies[bIdx].trail.removeAll(keepingCapacity: true)
                    trailRevision &+= 1
                } else {
                    bodies[bIdx].disruptionPhase = .accreting(elapsed: nextElapsed, targetPos: nextTargetPos)
                }
            }
        }

        // Dynamic non-particle VFX (comet tails) are stripped to keep Star Mode lightweight.
        if !cometTails.isEmpty {
            cometTails.removeAll(keepingCapacity: true)
        }
    }

    private func computeReaccretionTarget(
        forBodyIndex idx: Int,
        bounds: CGRect,
        region: StarSystemRegion?,
        stars: [StarBody]
    ) -> CGPoint {
        let body = bodies[idx]
        guard !stars.isEmpty else {
            return clampPoint(body.position, radius: body.radius, bounds: bounds)
        }
        var mSum: CGFloat = 0
        var bx: CGFloat = 0
        var by: CGFloat = 0
        for s in stars {
            let m = max(s.mass, 0.01)
            mSum += m
            bx += m * s.position.x
            by += m * s.position.y
        }
        let bCenter = mSum > 0 ? CGPoint(x: bx / mSum, y: by / mSum) : stars[0].position
        let maxRoche = stars.compactMap { star -> CGFloat? in
            let d = hypot(star.position.x - bCenter.x, star.position.y - bCenter.y)
            guard let rr = Self.rocheRadius(attractor: star, target: body) else { return nil }
            return d + rr
        }.max() ?? (body.radius + 90.0)
        let minSafe = max(maxRoche + 28.0, 110.0)
        let maxSafe = region.map { min($0.radiusX, $0.radiusY) * 0.84 } ?? (min(bounds.width, bounds.height) * 0.42)
        var targetR = min(max(body.targetOrbitRadius >= minSafe ? body.targetOrbitRadius : minSafe + 24.0, minSafe), max(minSafe, maxSafe))

        // Align `targetR` with an existing ring if it would otherwise straddle between two rings.
        let otherSats = bodies.indices.compactMap { j -> StarBody? in
            guard j != idx, bodies[j].systemID == body.systemID, !bodies[j].isPrimary, !bodies[j].isDisrupted, bodies[j].targetOrbitRadius > 1.0 else { return nil }
            return bodies[j]
        }.sorted { $0.targetOrbitRadius < $1.targetOrbitRadius }
        var rings: [(radius: CGFloat, maxR: CGFloat)] = []
        for sat in otherSats {
            if let last = rings.last, abs(sat.targetOrbitRadius - last.radius) <= 24.0 {
                rings[rings.count - 1] = ((last.radius + sat.targetOrbitRadius) * 0.5, max(last.maxR, sat.radius))
            } else {
                rings.append((sat.targetOrbitRadius, sat.radius))
            }
        }
        if let straddle = rings.filter({ abs(targetR - $0.radius) < (body.radius + $0.maxR + 20.0) })
            .min(by: { abs(targetR - $0.radius) < abs(targetR - $1.radius) }) {
            targetR = min(max(straddle.radius, minSafe), max(minSafe, maxSafe))
        } else if let outermost = rings.last, targetR < outermost.radius {
            targetR = min(max(outermost.radius, minSafe), max(minSafe, maxSafe))
        }

        // Scan 24 evenly-spaced angles around an immutable base angle to maximize edge-to-edge clearance.
        let others = bodies.indices.compactMap { j -> (pos: CGPoint, radius: CGFloat)? in
            guard j != idx, bodies[j].systemID == body.systemID, !bodies[j].isDisrupted else { return nil }
            return (bodies[j].position, bodies[j].radius)
        }
        let baseAngle = atan2(body.position.y - bCenter.y, body.position.x - bCenter.x)
        var bestAngle = baseAngle
        var bestClearance: CGFloat = -.infinity
        for step in 0..<24 {
            let candidateAngle = baseAngle + (2.0 * .pi * CGFloat(step) / 24.0)
            let p = CGPoint(x: bCenter.x + cos(candidateAngle) * targetR, y: bCenter.y + sin(candidateAngle) * targetR)
            let clamped = clampPoint(p, radius: body.radius, bounds: bounds)
            let minGap = others.map { hypot($0.pos.x - clamped.x, $0.pos.y - clamped.y) - ($0.radius + body.radius) }.min() ?? 9999.0
            if minGap > bestClearance {
                bestClearance = minGap
                bestAngle = candidateAngle
            }
        }
        let chosen = CGPoint(x: bCenter.x + cos(bestAngle) * targetR, y: bCenter.y + sin(bestAngle) * targetR)
        return clampPoint(chosen, radius: body.radius, bounds: bounds)
    }

    private mutating func resolveWallBounds(bounds: CGRect, restitution wallE: CGFloat, skipProjectiles: Bool = false, tidal: CGFloat = 0) {
        for idx in bodies.indices {
            if skipProjectiles && !bodies[idx].isPrimary { continue }
            let bodyWallE: CGFloat
            if !skipProjectiles && tidal > 0.001 {
                let bounceBlend = min(max(bodies[idx].excitement / StarPhysicsTuning.freeFlightExcitementThreshold, 0.0), 1.0)
                bodyWallE = wallE + (StarPhysicsTuning.wallRestitution - wallE) * bounceBlend
            } else {
                bodyWallE = wallE
            }
            let r = bodies[idx].radius
            let minX = bounds.minX + r
            let maxX = bounds.maxX - r
            let minY = bounds.minY + r
            let maxY = bounds.maxY - r

            if maxX >= minX {
                if bodies[idx].position.x < minX {
                    bodies[idx].position.x = minX
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dx < 0 {
                        bodies[idx].velocity.dx = -bodies[idx].velocity.dx * bodyWallE
                    }
                } else if bodies[idx].position.x > maxX {
                    bodies[idx].position.x = maxX
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dx > 0 {
                        bodies[idx].velocity.dx = -bodies[idx].velocity.dx * bodyWallE
                    }
                }
            } else {
                bodies[idx].position.x = bounds.midX
            }

            if maxY >= minY {
                if bodies[idx].position.y < minY {
                    bodies[idx].position.y = minY
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dy < 0 {
                        bodies[idx].velocity.dy = -bodies[idx].velocity.dy * bodyWallE
                    }
                } else if bodies[idx].position.y > maxY {
                    bodies[idx].position.y = maxY
                    if !bodies[idx].isDragging && !bodies[idx].isLocked && bodies[idx].velocity.dy > 0 {
                        bodies[idx].velocity.dy = -bodies[idx].velocity.dy * bodyWallE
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
            bodies[idx].slingshotState = .free
            bodies[idx].excitement = 0
            bodies[idx].needsOrbitLaneRefresh = false
            bodies[idx].disruptionPhase = .intact
            bodies[idx].tidalStress = 0
            bodies[idx].tidalAngle = 0
            bodies[idx].tidalDamage = 0
            bodies[idx].acceleration = acc[idx]
        }
        debris.removeAll(keepingCapacity: true)
        shockwaves.removeAll(keepingCapacity: true)
        plasmaClouds.removeAll(keepingCapacity: true)
        plasmaBridges.removeAll(keepingCapacity: true)
        jets.removeAll(keepingCapacity: true)
        cometTails.removeAll(keepingCapacity: true)
        trailRevision &+= 1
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

    // MARK: Gravity Slingshot Arena Arrangement

    /// Arranges pinned tasks into an arcade gravity slingshot course:
    /// heaviest tasks become stationary, repositionable gravity wells while lighter bodies
    /// line up in a waiting queue behind the movable launch point.
    mutating func arrangeForSlingshot(
        bounds: CGRect,
        gravityScale: CGFloat,
        spacingScale: CGFloat = 1.0,
        savedLaunchPoint: CGPoint? = nil
    ) {
        guard !bodies.isEmpty else { return }
        let safeSpacing = min(max(spacingScale.isFinite ? spacingScale : 1.0, 0.78), 1.15)
        let launchPoint = Self.clampedLaunchPoint(
            savedLaunchPoint ?? Self.defaultSlingshotLaunchPoint(in: bounds),
            in: bounds
        )
        slingshotLaunchPoint = launchPoint

        systems = [
            StarSystemRegion(
                id: Self.defaultSystemID,
                title: "",
                center: CGPoint(x: bounds.midX, y: bounds.midY),
                radiusX: max(180.0, bounds.width * 0.46),
                radiusY: max(160.0, bounds.height * 0.44),
                accentHex: "#7CE8FF"
            )
        ]

        for idx in bodies.indices {
            bodies[idx].systemID = Self.defaultSystemID
            bodies[idx].isLocked = false
            bodies[idx].offScreenTime = 0
            bodies[idx].flightTime = 0
            bodies[idx].flightDistancePt = 0
            bodies[idx].hasLeftScreen = false
            bodies[idx].returnedToScreenTime = 0
            bodies[idx].excitement = 0
            bodies[idx].needsOrbitLaneRefresh = false
            bodies[idx].disruptionPhase = .intact
            bodies[idx].tidalStress = 0
            bodies[idx].tidalAngle = 0
            bodies[idx].tidalDamage = 0
            bodies[idx].isDragging = false
            bodies[idx].pointerVelocity = .zero
            bodies[idx].velocity = .zero
            bodies[idx].acceleration = .zero
            bodies[idx].trail.removeAll(keepingCapacity: true)
        }
        debris.removeAll(keepingCapacity: true)
        shockwaves.removeAll(keepingCapacity: true)
        plasmaClouds.removeAll(keepingCapacity: true)
        plasmaBridges.removeAll(keepingCapacity: true)
        jets.removeAll(keepingCapacity: true)
        cometTails.removeAll(keepingCapacity: true)
        dragOriginByID.removeAll(keepingCapacity: true)
        pointerSamples.removeAll(keepingCapacity: true)

        let sorted = bodies.indices.sorted { a, b in
            if abs(bodies[a].rawMass - bodies[b].rawMass) > 1e-4 {
                return bodies[a].rawMass > bodies[b].rawMass
            }
            return bodies[a].id < bodies[b].id
        }

        if sorted.count == 1 {
            let soloIdx = sorted[0]
            bodies[soloIdx].isPrimary = false
            bodies[soloIdx].coreSlotIndex = 0
            bodies[soloIdx].coreCount = 1
            bodies[soloIdx].targetOrbitRadius = 0
            bodies[soloIdx].homePosition = nil
            bodies[soloIdx].slingshotState = .ready
            bodies[soloIdx].position = launchPoint
            bodies[soloIdx].velocity = .zero
            bodies[soloIdx].mass = max(bodies[soloIdx].rawMass, 1.0)
            bodies[soloIdx].acceleration = .zero
            trailRevision &+= 1
            return
        }

        let count = sorted.count
        let anchorCount = (count <= 1) ? 0 : (count >= 9 ? 3 : (count >= 5 ? 2 : 1))
        let normalizedCoords: [(CGFloat, CGFloat)]
        switch anchorCount {
        case 1:
            normalizedCoords = [(0.64, 0.52)]
        case 2:
            normalizedCoords = [(0.54, 0.62), (0.78, 0.40)]
        default:
            normalizedCoords = [(0.52, 0.34), (0.66, 0.68), (0.82, 0.42)]
        }

        let anchorIndices = Array(sorted[0..<anchorCount])
        let projectileIndices = Array(sorted[anchorCount..<count])

        for (slot, aIdx) in anchorIndices.enumerated() {
            let (rawNX, rawNY) = normalizedCoords[slot]
            let scaledNX = 0.64 + (rawNX - 0.64) * safeSpacing
            let scaledNY = 0.50 + (rawNY - 0.50) * safeSpacing
            let rawPos = CGPoint(
                x: bounds.minX + scaledNX * bounds.width,
                y: bounds.minY + scaledNY * bounds.height
            )
            let pad = bodies[aIdx].radius + 64.0
            let pos = CGPoint(
                x: min(max(rawPos.x, bounds.minX + pad), bounds.maxX - pad),
                y: min(max(rawPos.y, bounds.minY + pad), bounds.maxY - pad)
            )
            bodies[aIdx].isPrimary = true
            bodies[aIdx].coreSlotIndex = slot
            bodies[aIdx].coreCount = anchorCount
            bodies[aIdx].targetOrbitRadius = 0
            bodies[aIdx].slingshotState = .free
            bodies[aIdx].position = pos
            bodies[aIdx].homePosition = pos
            bodies[aIdx].velocity = .zero
            bodies[aIdx].mass = min(max(bodies[aIdx].rawMass * 4.5, 260.0), 540.0)
        }

        // Stage projectiles in an arcade queue: first sits ready at launchPoint, rest wait in line behind it.
        for (pRank, pIdx) in projectileIndices.enumerated() {
            bodies[pIdx].isPrimary = false
            bodies[pIdx].coreSlotIndex = 0
            bodies[pIdx].coreCount = anchorCount
            bodies[pIdx].targetOrbitRadius = 0
            bodies[pIdx].homePosition = nil
            bodies[pIdx].mass = 0.25
            bodies[pIdx].velocity = .zero
            bodies[pIdx].acceleration = .zero
            bodies[pIdx].slingshotState = (pRank == 0) ? .ready : .queued(pRank - 1)
            if pRank == 0 {
                bodies[pIdx].position = launchPoint
            }
        }

        if projectileIndices.count > 1 {
            let layout = slingshotQueueSlotPositions(bounds: bounds)
            for pIdx in projectileIndices.dropFirst() {
                if let slotPos = layout.slots[bodies[pIdx].id] {
                    bodies[pIdx].position = slotPos
                }
            }
        }

        trailRevision &+= 1
    }

    /// Computes a non-overlapping perimeter spawn position and gentle slingshot flyby velocity for a newly pinned body.
    static func slingshotSpawnState(
        radius: CGFloat,
        existing: [StarBody],
        bounds: CGRect,
        gravityScale: CGFloat
    ) -> (position: CGPoint, velocity: CGVector) {
        let anchors = existing.filter(\.isPrimary)
        let targetAnchor = anchors.min(by: { $0.coreSlotIndex < $1.coreSlotIndex }) ?? existing.max(by: { $0.mass < $1.mass })
        let fallbackPos = CGPoint(x: bounds.minX + radius + 36.0, y: bounds.midY)
        guard let anchor = targetAnchor else {
            return (fallbackPos, .zero)
        }

        var chosenPos = fallbackPos
        let goldenAngle: CGFloat = 2.399963229728653
        for step in 0..<24 {
            let ang = goldenAngle * CGFloat(existing.count + step + 1)
            let rx = max(120.0, bounds.width * 0.44 - radius)
            let ry = max(100.0, bounds.height * 0.42 - radius)
            let candidate = CGPoint(
                x: min(max(bounds.midX + cos(ang) * rx, bounds.minX + radius + 24.0), bounds.maxX - radius - 24.0),
                y: min(max(bounds.midY + sin(ang) * ry, bounds.minY + radius + 24.0), bounds.maxY - radius - 24.0)
            )
            let clear = existing.allSatisfy { other in
                let gap: CGFloat = other.isPrimary ? 72.0 : 28.0
                return hypot(candidate.x - other.position.x, candidate.y - other.position.y) >= (other.radius + radius + gap)
            }
            if clear {
                chosenPos = candidate
                break
            }
        }

        let dx = anchor.position.x - chosenPos.x
        let dy = anchor.position.y - chosenPos.y
        let dist = max(hypot(dx, dy), 140.0)
        let nx = -dy / dist
        let ny = dx / dist
        let impactParam = anchor.radius + radius + 64.0
        let aimX = anchor.position.x + nx * impactParam
        let aimY = anchor.position.y + ny * impactParam
        let ax = aimX - chosenPos.x
        let ay = aimY - chosenPos.y
        let aLen = max(hypot(ax, ay), 1.0)
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0.05)
        let launchSpeed = min(
            StarPhysicsTuning.maxSlingshotLaunchSpeed * 0.65,
            1.05 * sqrt(gEff * max(anchor.mass, 260.0) / dist)
        )
        return (chosenPos, CGVector(dx: (ax / aLen) * launchSpeed, dy: (ay / aLen) * launchSpeed))
    }

    // MARK: Non-Mutating Orbit Trajectory Preview

    func predictTrajectory(
        for id: String,
        steps: Int = 48,
        dt: CGFloat = 1.0 / 30.0,
        bounds: CGRect,
        gravityScale: CGFloat,
        tidalCircularization: CGFloat = 0.0,
        slingshotMode: Bool = false
    ) -> [CGPoint] {
        guard let targetIdx = bodies.firstIndex(where: { $0.id == id }) else { return [] }
        if slingshotMode {
            let target = bodies[targetIdx]
            if target.isPrimary { return [] }
            let wells = bodies.compactMap { b -> (pos: CGPoint, mass: CGFloat, radius: CGFloat)? in
                guard b.isPrimary && b.systemID == target.systemID else { return nil }
                return (b.position, b.mass, b.radius)
            }
            var pos = target.position
            var vel = target.isDragging ? slingshotLaunchVelocity(for: id) : target.velocity
            var offScreenTime = target.offScreenTime
            let rSelf = target.radius
            let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0)
            let soft = StarPhysicsTuning.slingshotSofteningFactor
            let clampedDt = CGFloat(min(max(TimeInterval(dt), 0), StarPhysicsTuning.maxFrameStep))
            let substeps = 2
            let subDt = clampedDt / CGFloat(substeps)
            let maxOff: CGFloat = 2600.0
            let cMinX = bounds.minX - maxOff
            let cMaxX = bounds.maxX + maxOff
            let cMinY = bounds.minY - maxOff
            let cMaxY = bounds.maxY + maxOff

            func wellAcc(at p: CGPoint, velocity v: CGVector, offTime: TimeInterval) -> CGVector {
                var a = CGVector.zero
                for w in wells {
                    let dx = w.pos.x - p.x
                    let dy = w.pos.y - p.y
                    let eps = soft * (rSelf + w.radius)
                    let distSq = dx * dx + dy * dy + eps * eps
                    let dist = sqrt(distSq)
                    guard dist > 1e-6 else { continue }
                    let invDist3 = 1.0 / (distSq * dist)
                    a.dx += gEff * w.mass * dx * invDist3
                    a.dy += gEff * w.mass * dy * invDist3
                }
                let dxOut: CGFloat = p.x < bounds.minX ? (p.x - bounds.minX) : (p.x > bounds.maxX ? (p.x - bounds.maxX) : 0)
                let dyOut: CGFloat = p.y < bounds.minY ? (p.y - bounds.minY) : (p.y > bounds.maxY ? (p.y - bounds.maxY) : 0)
                if dxOut != 0 || dyOut != 0 {
                    let boost = 1.0 + min(max(CGFloat(offTime) - 3.5, 0.0) * 0.45, 2.5)
                    a.dx += (-0.68 * dxOut + 0.16 * (bounds.midX - p.x)) * boost
                    a.dy += (-0.68 * dyOut + 0.16 * (bounds.midY - p.y)) * boost
                    let spd = hypot(v.dx, v.dy)
                    if spd > 950.0 {
                        let drag = 0.22 * (spd - 950.0) / spd
                        a.dx -= drag * v.dx
                        a.dy -= drag * v.dy
                    }
                }
                return a
            }

            var points: [CGPoint] = [pos]
            points.reserveCapacity(steps + 1)
            if clampedDt <= 0 { return points }

            for _ in 0..<steps {
                var a = wellAcc(at: pos, velocity: vel, offTime: offScreenTime)
                for _ in 0..<substeps {
                    vel.dx += 0.5 * a.dx * subDt
                    vel.dy += 0.5 * a.dy * subDt
                    pos.x += vel.dx * subDt
                    pos.y += vel.dy * subDt
                    a = wellAcc(at: pos, velocity: vel, offTime: offScreenTime)
                    vel.dx += 0.5 * a.dx * subDt
                    vel.dy += 0.5 * a.dy * subDt
                    vel = clampVector(vel, maxMagnitude: StarPhysicsTuning.maxSpeed)
                    if pos.x < cMinX || pos.x > cMaxX || pos.y < cMinY || pos.y > cMaxY {
                        pos.x = min(max(pos.x, cMinX), cMaxX)
                        pos.y = min(max(pos.y, cMinY), cMaxY)
                    }
                }
                if bounds.contains(pos) {
                    offScreenTime = 0
                } else {
                    offScreenTime += TimeInterval(clampedDt)
                }
                points.append(pos)
            }
            return points
        }

        var ghost = self
        ghost.debris.removeAll(keepingCapacity: true)
        ghost.shockwaves.removeAll(keepingCapacity: true)
        ghost.plasmaClouds.removeAll(keepingCapacity: true)
        ghost.plasmaBridges.removeAll(keepingCapacity: true)
        ghost.jets.removeAll(keepingCapacity: true)
        ghost.cometTails.removeAll(keepingCapacity: true)
        if ghost.bodies[targetIdx].isDragging {
            let vel = ghost.bodies[targetIdx].pointerVelocity
            let releaseSpeed = hypot(vel.dx, vel.dy)
            ghost.bodies[targetIdx].isDragging = false
            ghost.bodies[targetIdx].velocity = vel
            let releaseExcite: CGFloat = releaseSpeed >= 40.0
                ? min(1.0, 0.52 + (releaseSpeed - 40.0) / 380.0)
                : 0.35
            ghost.bodies[targetIdx].excitement = max(ghost.bodies[targetIdx].excitement, releaseExcite)
            if !ghost.bodies[targetIdx].isPrimary && ghost.bodies[targetIdx].excitement >= StarPhysicsTuning.freeFlightExcitementThreshold {
                ghost.bodies[targetIdx].needsOrbitLaneRefresh = true
            }
        }
        var points: [CGPoint] = [ghost.bodies[targetIdx].position]
        points.reserveCapacity(steps + 1)
        var previewSettings = StarSettings.default
        previewSettings.gravityScale = Double(gravityScale)
        previewSettings.tidalCircularization = Double(tidalCircularization)
        previewSettings.slingshotModeEnabled = false
        previewSettings.orbitTrailLength = 24
        for _ in 0..<steps {
            ghost.step(dt: TimeInterval(dt), bounds: bounds, settings: previewSettings)
            points.append(ghost.bodies[targetIdx].position)
        }
        return points
    }

    // MARK: Recommended Optimal Fastest Slingshot Trajectory

    /// Searches candidate launch angles around all stationary gravity wells and returns the
    /// collision-free trajectory that achieves the highest gravity-boosted peak speed.
    func recommendedSlingshotTrajectory(
        bounds: CGRect,
        gravityScale: CGFloat
    ) -> RecommendedSlingshotTrajectory? {
        let wells = bodies.compactMap { b -> (pos: CGPoint, mass: CGFloat, radius: CGFloat)? in
            guard b.isPrimary else { return nil }
            return (b.position, b.mass, b.radius)
        }
        guard !wells.isEmpty else { return nil }

        let lp = resolvedSlingshotLaunchPoint(in: bounds)
        let readyBody = bodies.first { $0.slingshotState == .ready || $0.slingshotState == .advancing }
        let rSelf = readyBody?.radius ?? bodies.first { !$0.isPrimary }?.radius ?? 28.0
        let gEff = StarPhysicsTuning.gravitationalConstant * max(gravityScale, 0)
        let soft = StarPhysicsTuning.slingshotSofteningFactor
        let pullBounds = bounds.insetBy(dx: 36.0, dy: 36.0)
        let maxPullCap: CGFloat = 240.0
        let minPull: CGFloat = 85.0

        func maxSafePullDistance(dx: CGFloat, dy: CGFloat) -> CGFloat {
            let rx = -dx
            let ry = -dy
            var tMax = maxPullCap
            if rx > 1e-4 {
                tMax = min(tMax, (pullBounds.maxX - lp.x) / rx)
            } else if rx < -1e-4 {
                tMax = min(tMax, (pullBounds.minX - lp.x) / rx)
            }
            if ry > 1e-4 {
                tMax = min(tMax, (pullBounds.maxY - lp.y) / ry)
            } else if ry < -1e-4 {
                tMax = min(tMax, (pullBounds.minY - lp.y) / ry)
            }
            return tMax
        }

        func evaluate(angle: CGFloat) -> (score: CGFloat, rec: RecommendedSlingshotTrajectory)? {
            let ux = cos(angle)
            let uy = sin(angle)
            let pullDist = maxSafePullDistance(dx: ux, dy: uy)
            guard pullDist >= minPull else { return nil }

            let suggestedPull = CGPoint(x: lp.x - ux * pullDist, y: lp.y - uy * pullDist)
            let launchVel = clampVector(
                CGVector(dx: ux * pullDist * StarPhysicsTuning.slingshotPullGain, dy: uy * pullDist * StarPhysicsTuning.slingshotPullGain),
                maxMagnitude: StarPhysicsTuning.maxSlingshotLaunchSpeed
            )

            var pos = lp
            var vel = launchVel
            var offScreenTime: TimeInterval = 0
            let dt: CGFloat = 1.0 / 30.0
            let substeps = 2
            let subDt = dt / CGFloat(substeps)
            let maxOff: CGFloat = 2600.0
            let cMinX = bounds.minX - maxOff
            let cMaxX = bounds.maxX + maxOff
            let cMinY = bounds.minY - maxOff
            let cMaxY = bounds.maxY + maxOff

            func wellAcc(at p: CGPoint, velocity v: CGVector, offTime: TimeInterval) -> CGVector {
                var a = CGVector.zero
                for w in wells {
                    let dx = w.pos.x - p.x
                    let dy = w.pos.y - p.y
                    let eps = soft * (rSelf + w.radius)
                    let distSq = dx * dx + dy * dy + eps * eps
                    let dist = sqrt(distSq)
                    guard dist > 1e-6 else { continue }
                    let invDist3 = 1.0 / (distSq * dist)
                    a.dx += gEff * w.mass * dx * invDist3
                    a.dy += gEff * w.mass * dy * invDist3
                }
                let dxOut: CGFloat = p.x < bounds.minX ? (p.x - bounds.minX) : (p.x > bounds.maxX ? (p.x - bounds.maxX) : 0)
                let dyOut: CGFloat = p.y < bounds.minY ? (p.y - bounds.minY) : (p.y > bounds.maxY ? (p.y - bounds.maxY) : 0)
                if dxOut != 0 || dyOut != 0 {
                    let boost = 1.0 + min(max(CGFloat(offTime) - 3.5, 0.0) * 0.45, 2.5)
                    a.dx += (-0.68 * dxOut + 0.16 * (bounds.midX - p.x)) * boost
                    a.dy += (-0.68 * dyOut + 0.16 * (bounds.midY - p.y)) * boost
                    let spd = hypot(v.dx, v.dy)
                    if spd > 950.0 {
                        let drag = 0.22 * (spd - 950.0) / spd
                        a.dx -= drag * v.dx
                        a.dy -= drag * v.dy
                    }
                }
                return a
            }

            var path: [CGPoint] = [pos]
            path.reserveCapacity(65)
            var peakSpeed = hypot(vel.dx, vel.dy)
            var grazedWells = Set<Int>()
            var totalDeflection: CGFloat = 0
            var prevDir = atan2(vel.dy, vel.dx)

            for _ in 0..<64 {
                var a = wellAcc(at: pos, velocity: vel, offTime: offScreenTime)
                for _ in 0..<substeps {
                    vel.dx += 0.5 * a.dx * subDt
                    vel.dy += 0.5 * a.dy * subDt
                    pos.x += vel.dx * subDt
                    pos.y += vel.dy * subDt
                    a = wellAcc(at: pos, velocity: vel, offTime: offScreenTime)
                    vel.dx += 0.5 * a.dx * subDt
                    vel.dy += 0.5 * a.dy * subDt
                    vel = clampVector(vel, maxMagnitude: StarPhysicsTuning.maxSpeed)

                    for (wIdx, w) in wells.enumerated() {
                        let dist = hypot(pos.x - w.pos.x, pos.y - w.pos.y)
                        if dist < (rSelf + w.radius + 5.0) {
                            return nil
                        }
                        if dist <= (w.radius + rSelf + 170.0) {
                            grazedWells.insert(wIdx)
                        }
                    }

                    if pos.x < cMinX || pos.x > cMaxX || pos.y < cMinY || pos.y > cMaxY {
                        pos.x = min(max(pos.x, cMinX), cMaxX)
                        pos.y = min(max(pos.y, cMinY), cMaxY)
                    }
                }
                let spd = hypot(vel.dx, vel.dy)
                if spd > peakSpeed { peakSpeed = spd }
                if bounds.contains(pos) {
                    offScreenTime = 0
                    let dir = atan2(vel.dy, vel.dx)
                    var d = dir - prevDir
                    while d > .pi { d -= 2.0 * .pi }
                    while d <= -.pi { d += 2.0 * .pi }
                    totalDeflection += abs(d)
                    prevDir = dir
                } else {
                    offScreenTime += TimeInterval(dt)
                }
                path.append(pos)
            }

            let score = peakSpeed + CGFloat(min(grazedWells.count, 2)) * 220.0 + min(totalDeflection, 2.5) * 140.0
            let rec = RecommendedSlingshotTrajectory(
                launchPoint: lp,
                suggestedPullPoint: suggestedPull,
                launchVelocity: launchVel,
                path: path,
                peakSpeedPtPerSec: peakSpeed
            )
            return (score, rec)
        }

        var candidateAngles: [CGFloat] = []
        candidateAngles.reserveCapacity(48 + wells.count * 2)
        for i in 0..<48 {
            candidateAngles.append((2.0 * .pi * CGFloat(i)) / 48.0)
        }
        for w in wells {
            let dx = w.pos.x - lp.x
            let dy = w.pos.y - lp.y
            let dist = max(hypot(dx, dy), 1.0)
            let baseAngle = atan2(dy, dx)
            let offset = asin(min(0.95, (w.radius + rSelf + 22.0) / dist))
            candidateAngles.append(baseAngle + offset)
            candidateAngles.append(baseAngle - offset)
        }

        var best: (angle: CGFloat, score: CGFloat, rec: RecommendedSlingshotTrajectory)?
        for angle in candidateAngles {
            guard let res = evaluate(angle: angle) else { continue }
            if best == nil || res.score > best!.score {
                best = (angle, res.score, res.rec)
            }
        }
        guard var currentBest = best else { return nil }

        // Local refinement around the winning angle (±6° in 1.5° increments)
        let degToRad: CGFloat = .pi / 180.0
        for step in -4...4 where step != 0 {
            let refinedAngle = currentBest.angle + CGFloat(step) * 1.5 * degToRad
            guard let res = evaluate(angle: refinedAngle) else { continue }
            if res.score > currentBest.score {
                currentBest = (refinedAngle, res.score, res.rec)
            }
        }
        return currentBest.rec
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
