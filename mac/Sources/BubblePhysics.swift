import CBox2D
import CoreGraphics
import Foundation

// MARK: - Screen Edge

/// Screen border to which a desktop bubble can cohere.
enum BubbleEdge: String, Codable, Equatable, Hashable, CaseIterable {
    case left, right, top, bottom

    /// Unit normal pointing from the screen edge inward into the desktop (`+y` is up in Cocoa screen space).
    var inwardNormal: CGVector {
        switch self {
        case .left: CGVector(dx: 1, dy: 0)
        case .right: CGVector(dx: -1, dy: 0)
        case .bottom: CGVector(dx: 0, dy: 1)
        case .top: CGVector(dx: 0, dy: -1)
        }
    }
}

// MARK: - Simulation Constants

enum BubblePhysicsTuning {
    /// Box2D meter scale (`100 pt = 1 m`) so typical bubbles (`~1 m`) sit inside Box2D's optimal range.
    static let pointsPerMeter: CGFloat = 100.0
    /// Maximum frame delta accepted before clamping, preventing post-sleep spikes.
    static let maxFrameStep: CGFloat = 1.0 / 30.0
    /// Box2D v3 substeps per frame for crisp, tunnel-free swept drags and elastic collisions.
    static let box2DSubsteps: Int32 = 4
    /// Elastic restitution between colliding glass bubbles.
    static let bubbleRestitution: CGFloat = 0.82
    /// Elastic restitution against screen boundaries for crisp, lively rebounds.
    static let wallRestitution: CGFloat = 0.80
    /// Box2D linear damping (`1/s`) for silky air-hockey / liquid glide.
    static let box2DLinearDamping: Float = 0.48
    /// Subtle tangential Coulomb friction on glancing contacts (never sticky).
    static let tangentialFriction: CGFloat = 0.03
    /// Peak gravity acceleration in `pt/s²` at full tilt (`|gravity| == 1`).
    static let gravityAcceleration: CGFloat = 950.0
    /// Distance from `visibleFrame` within which gentle edge cohesion engages.
    static let cohesionBand: CGFloat = 22.0
    /// Gap below which a bubble is considered adhered flush to the edge.
    static let adhesionDistance: CGFloat = 3.5
    /// Distance a dragged or struck bubble must move away from an edge to detach cleanly.
    static let breakawayDistance: CGFloat = 32.0
    /// Exponential pull rate (`1/s`) drawing a slowly resting bubble gently onto an edge.
    static let cohesionPullRate: CGFloat = 8.5
    /// Maximum normal speed (`pt/s`) at which a free bubble is captured by edge cohesion.
    static let cohesionCaptureSpeed: CGFloat = 35.0
    /// Cooldown (`s`) after a border hit during which edge cohesion cannot trap a rebounding bubble.
    static let bounceCooldownDuration: TimeInterval = 0.35
    /// Inward normal speed (`pt/s`) sufficient to break edge adhesion.
    static let breakawaySpeed: CGFloat = 95.0
    /// Fraction of tangential speed retained per second while gliding along an edge.
    static let edgeGlideDamping: CGFloat = 0.55
    /// Normal approach speeds below this threshold (`pt/s`) settle cleanly without micro-chatter.
    static let restingBounceCutoff: CGFloat = 45.0
    /// Natural angular frequency (`rad/s`) for basketball-like elastic impact compression.
    static let impactSpringOmega: CGFloat = 32.0
    /// Underdamped ratio (`ζ < 1`) giving a crisp ~18% rebound past spherical before settling.
    static let impactSpringDamping: CGFloat = 0.48
    /// Minimum normal approach speed (`pt/s`) that triggers visible impact compression.
    static let impactMinApproachSpeed: CGFloat = 38.0
    /// Reference approach speed (`pt/s`) at which compression reaches peak design amplitude.
    static let impactReferenceSpeed: CGFloat = 680.0
    /// Speed threshold below which a supported body is considered stationary.
    static let sleepSpeed: CGFloat = 1.2
    /// Consecutive low-motion steps required to sleep when gravity is actively tilting.
    static let gravitySleepFrames: Int = 18
    /// Hard safety ceiling on velocity magnitude (`pt/s`).
    static let maxSpeed: CGFloat = 4500.0
    /// Maximum flick speed imparted on cursor release (`pt/s`).
    static let maxFlickSpeed: CGFloat = 3400.0
    /// Surface-to-surface gap within which gentle bubble-to-bubble cohesion engages.
    static let bubbleCohesionBand: CGFloat = 20.0
    /// Surface separation required to detach cohered bubbles cleanly.
    static let bubbleCohesionBreakaway: CGFloat = 30.0
    /// Maximum relative approach speed (`pt/s`) captured by bubble-to-bubble cohesion.
    static let bubbleCohesionCaptureSpeed: CGFloat = 140.0
    /// Minimum relative normal collision speed (`pt/s`) required for two bubbles to rebound
    /// elastically apart when cohesion is enabled; softer impacts stick together.
    static let bubbleBounceSpeedThreshold: CGFloat = 260.0
    /// Relative separation speed (`pt/s`) sufficient to break an existing bubble-to-bubble bond.
    static let bubbleCohesionBreakawaySpeed: CGFloat = 140.0
    /// Exponential pull rate (`1/s`) drawing slowly touching bubbles into meniscus contact.
    static let bubbleCohesionPullRate: CGFloat = 7.5
    /// Cooldown (`s`) after an energetic bubble-to-bubble bounce during which cohesion stays off.
    static let bubbleBounceCooldown: TimeInterval = 0.25
}

// MARK: - Bubble-to-Bubble Cohesion Contact

/// Active surface-tension contact between a bubble and one neighboring bubble.
struct BubbleNeighborContact: Equatable {
    let partnerID: String
    /// Unit vector pointing from this bubble's center toward `partnerID`'s center.
    var normal: CGVector
    /// Surface-to-surface gap (`centerDistance - (r1 + r2)`), clamped at `>= 0`.
    var gap: CGFloat
    /// Smooth meniscus cohesion intensity in `0...1`.
    var strength: CGFloat
    /// Radius of `partnerID` for Laplace curvature and Plateau meniscus geometry.
    var partnerRadius: CGFloat
}

// MARK: - Rigid Circle Body

/// Pure-Swift 2D circular body representing one desktop bubble.
struct BubbleBody: Equatable {
    let id: String
    var position: CGPoint
    var velocity: CGVector = .zero
    var radius: CGFloat
    var isDragging: Bool = false
    /// When `true` (e.g. while the detail card is open), the bubble stays locked in place
    /// as a kinematic collider so other bubbles bounce off it realistically.
    var isLocked: Bool = false
    var adheredEdge: BubbleEdge?
    /// Visual meniscus edge deformation in `0...1`.
    var squish: CGFloat = 0
    /// Elastic liquid-glass collision wobble in `-0.45...1.0` (`> 0` compressed, `< 0` rebound elongation).
    var impactSquish: CGFloat = 0
    /// Instantaneous rate of change (`1/s`) of `impactSquish` for damped spring rebound.
    var impactSquishVelocity: CGFloat = 0
    /// Collision contact axis in radians for directional impact wobble.
    var impactAngle: CGFloat = 0
    /// Outward unit normal from bubble center toward the impact surface or neighbor.
    var impactNormal: CGVector = .zero
    /// Smoothed cursor velocity (`pt/s`) while actively dragged.
    var pointerVelocity: CGVector = .zero
    /// Previous step position for swept kinematic dragging.
    var lastDragPosition: CGPoint?
    /// Remaining seconds before edge cohesion can re-engage after a wall bounce.
    var bounceCooldown: TimeInterval = 0
    /// Remaining seconds before bubble-to-bubble cohesion can re-engage after an energetic bounce.
    var bubbleCollisionCooldown: TimeInterval = 0
    /// Per-edge meniscus intensity in `0...1` (supports simultaneous corner adhesion).
    var edgeSquishes: [BubbleEdge: CGFloat] = [:]
    /// Active meniscus contacts with neighboring bubbles.
    var neighborContacts: [BubbleNeighborContact] = []
    /// Number of consecutive steps spent genuinely at rest.
    var restingFrames: Int = 0

    /// Mass is proportional to 2D bubble area (`πr²`, constant factor omitted).
    var mass: CGFloat { max(radius * radius, 1.0) }

    /// Dragged and locked bubbles act with infinite effective mass so collisions transfer full momentum cleanly.
    var inverseMass: CGFloat { (isDragging || isLocked) ? 0 : 1.0 / mass }

    var speed: CGFloat { hypot(velocity.dx, velocity.dy) }

    init(
        id: String,
        position: CGPoint,
        velocity: CGVector = .zero,
        radius: CGFloat,
        isDragging: Bool = false,
        isLocked: Bool = false,
        adheredEdge: BubbleEdge? = nil,
        squish: CGFloat = 0,
        impactSquish: CGFloat = 0,
        impactSquishVelocity: CGFloat = 0,
        impactAngle: CGFloat = 0,
        impactNormal: CGVector = .zero,
        pointerVelocity: CGVector = .zero,
        lastDragPosition: CGPoint? = nil,
        bounceCooldown: TimeInterval = 0,
        bubbleCollisionCooldown: TimeInterval = 0,
        edgeSquishes: [BubbleEdge: CGFloat] = [:],
        neighborContacts: [BubbleNeighborContact] = [],
        restingFrames: Int = 0
    ) {
        self.id = id
        self.position = position
        self.velocity = velocity
        self.radius = radius
        self.isDragging = isDragging
        self.isLocked = isLocked
        self.adheredEdge = adheredEdge
        self.squish = squish
        self.impactSquish = impactSquish
        self.impactSquishVelocity = impactSquishVelocity
        self.impactAngle = impactAngle
        self.impactNormal = impactNormal
        self.pointerVelocity = pointerVelocity
        self.lastDragPosition = lastDragPosition
        self.bounceCooldown = bounceCooldown
        self.bubbleCollisionCooldown = bubbleCollisionCooldown
        self.edgeSquishes = edgeSquishes
        self.neighborContacts = neighborContacts
        self.restingFrames = restingFrames
    }
}

// MARK: - Box2D v3 Native Simulation Backend

/// Owns the C `b2WorldId` lifecycle, static screen-boundary walls, and dynamic/kinematic circle shapes.
private final class Box2DSimulation {
    struct BodyHandle {
        var bodyId: b2BodyId
        var shapeId: b2ShapeId
        var radius: CGFloat
    }

    let worldId: b2WorldId
    private var wallBodyId: b2BodyId = b2_nullBodyId
    private var wallShapeIds: Set<UInt64> = []
    private var lastWallBounds: CGRect = .null
    private var handlesByID: [String: BodyHandle] = [:]
    private var idByShapeKey: [UInt64: String] = [:]

    init() {
        var worldDef = b2DefaultWorldDef()
        worldDef.gravity = b2Vec2(x: 0, y: 0)
        worldDef.restitutionThreshold = Float(BubblePhysicsTuning.restingBounceCutoff / BubblePhysicsTuning.pointsPerMeter)
        worldDef.hitEventThreshold = 0.35
        worldDef.maxContactPushSpeed = 8.0
        worldDef.contactDampingRatio = 4.0
        worldDef.enableSleep = false
        worldDef.enableContinuous = true
        self.worldId = b2CreateWorld(&worldDef)
    }

    deinit {
        b2DestroyWorld(worldId)
    }

    func syncBounds(_ bounds: CGRect) {
        guard bounds != lastWallBounds, bounds.width > 1, bounds.height > 1 else { return }
        lastWallBounds = bounds

        if wallBodyId.index1 != 0 {
            b2DestroyBody(wallBodyId)
            wallBodyId = b2_nullBodyId
            wallShapeIds.removeAll(keepingCapacity: true)
        }

        var wallDef = b2DefaultBodyDef()
        wallDef.type = b2_staticBody
        wallBodyId = b2CreateBody(worldId, &wallDef)

        let ppm = BubblePhysicsTuning.pointsPerMeter
        let minX = Float(bounds.minX / ppm)
        let maxX = Float(bounds.maxX / ppm)
        let minY = Float(bounds.minY / ppm)
        let maxY = Float(bounds.maxY / ppm)

        let segments = [
            b2Segment(point1: b2Vec2(x: minX, y: minY), point2: b2Vec2(x: maxX, y: minY)), // bottom
            b2Segment(point1: b2Vec2(x: maxX, y: minY), point2: b2Vec2(x: maxX, y: maxY)), // right
            b2Segment(point1: b2Vec2(x: maxX, y: maxY), point2: b2Vec2(x: minX, y: maxY)), // top
            b2Segment(point1: b2Vec2(x: minX, y: maxY), point2: b2Vec2(x: minX, y: minY))  // left
        ]

        var shapeDef = b2DefaultShapeDef()
        shapeDef.density = 0.0
        shapeDef.material.restitution = Float(BubblePhysicsTuning.wallRestitution)
        shapeDef.material.friction = Float(BubblePhysicsTuning.tangentialFriction)
        shapeDef.enableHitEvents = true

        for var seg in segments {
            let sid = b2CreateSegmentShape(wallBodyId, &shapeDef, &seg)
            wallShapeIds.insert(b2StoreShapeId(sid))
        }
    }

    func syncBodies(_ bodies: [BubbleBody]) {
        let activeIDs = Set(bodies.map(\.id))
        for existingID in Array(handlesByID.keys) where !activeIDs.contains(existingID) {
            if let removed = handlesByID.removeValue(forKey: existingID) {
                idByShapeKey.removeValue(forKey: b2StoreShapeId(removed.shapeId))
                b2DestroyBody(removed.bodyId)
            }
        }

        let ppm = BubblePhysicsTuning.pointsPerMeter
        let identityRot = b2MakeRot(0)

        for body in bodies {
            let posMeters = b2Vec2(x: Float(body.position.x / ppm), y: Float(body.position.y / ppm))
            let velMeters = b2Vec2(x: Float(body.velocity.dx / ppm), y: Float(body.velocity.dy / ppm))

            if var handle = handlesByID[body.id] {
                if abs(handle.radius - body.radius) > 0.05 {
                    var circle = b2Circle(center: b2Vec2(x: 0, y: 0), radius: Float(max(body.radius, 1.0) / ppm))
                    b2Shape_SetCircle(handle.shapeId, &circle)
                    b2Body_ApplyMassFromShapes(handle.bodyId)
                    handle.radius = body.radius
                    handlesByID[body.id] = handle
                }

                let isKinematic = body.isDragging || body.isLocked
                let desiredType: b2BodyType = isKinematic ? b2_kinematicBody : b2_dynamicBody
                if b2Body_GetType(handle.bodyId) != desiredType {
                    b2Body_SetType(handle.bodyId, desiredType)
                    b2Body_SetLinearDamping(handle.bodyId, isKinematic ? 0.0 : BubblePhysicsTuning.box2DLinearDamping)
                    if desiredType == b2_dynamicBody {
                        b2Body_ApplyMassFromShapes(handle.bodyId)
                    }
                }

                let curPos = b2Body_GetPosition(handle.bodyId)
                if abs(curPos.x - posMeters.x) > 1e-4 || abs(curPos.y - posMeters.y) > 1e-4 {
                    b2Body_SetTransform(handle.bodyId, posMeters, identityRot)
                }

                if body.isLocked && !body.isDragging {
                    let curVel = b2Body_GetLinearVelocity(handle.bodyId)
                    if abs(curVel.x) > 1e-4 || abs(curVel.y) > 1e-4 {
                        b2Body_SetLinearVelocity(handle.bodyId, b2Vec2(x: 0, y: 0))
                    }
                } else if !body.isDragging {
                    let curVel = b2Body_GetLinearVelocity(handle.bodyId)
                    if abs(curVel.x - velMeters.x) > 1e-4 || abs(curVel.y - velMeters.y) > 1e-4 {
                        b2Body_SetLinearVelocity(handle.bodyId, velMeters)
                    }
                }
            } else {
                let isKinematic = body.isDragging || body.isLocked
                var bodyDef = b2DefaultBodyDef()
                bodyDef.type = isKinematic ? b2_kinematicBody : b2_dynamicBody
                bodyDef.position = posMeters
                bodyDef.rotation = identityRot
                bodyDef.linearVelocity = isKinematic ? b2Vec2(x: 0, y: 0) : velMeters
                bodyDef.linearDamping = isKinematic ? 0.0 : BubblePhysicsTuning.box2DLinearDamping
                bodyDef.fixedRotation = true
                bodyDef.isBullet = true
                let b2Id = b2CreateBody(worldId, &bodyDef)

                var shapeDef = b2DefaultShapeDef()
                shapeDef.density = 1.0
                shapeDef.material.restitution = Float(BubblePhysicsTuning.bubbleRestitution)
                shapeDef.material.friction = Float(BubblePhysicsTuning.tangentialFriction)
                shapeDef.enableHitEvents = true

                var circle = b2Circle(center: b2Vec2(x: 0, y: 0), radius: Float(max(body.radius, 1.0) / ppm))
                let shapeId = b2CreateCircleShape(b2Id, &shapeDef, &circle)

                handlesByID[body.id] = BodyHandle(bodyId: b2Id, shapeId: shapeId, radius: body.radius)
                idByShapeKey[b2StoreShapeId(shapeId)] = body.id
            }
        }
    }

    func prepareKinematicSweep(id: String, startPosition: CGPoint, velocityPointsPerSecond: CGVector) {
        guard let handle = handlesByID[id] else { return }
        let ppm = BubblePhysicsTuning.pointsPerMeter
        let posMeters = b2Vec2(x: Float(startPosition.x / ppm), y: Float(startPosition.y / ppm))
        let velMeters = b2Vec2(x: Float(velocityPointsPerSecond.dx / ppm), y: Float(velocityPointsPerSecond.dy / ppm))
        b2Body_SetTransform(handle.bodyId, posMeters, b2MakeRot(0))
        b2Body_SetLinearVelocity(handle.bodyId, velMeters)
    }

    func step(
        dt: CGFloat,
        gravityPointsPerSecondSquared: CGVector,
        substeps: Int32 = BubblePhysicsTuning.box2DSubsteps
    ) {
        let ppm = BubblePhysicsTuning.pointsPerMeter
        b2World_SetGravity(
            worldId,
            b2Vec2(
                x: Float(gravityPointsPerSecondSquared.dx / ppm),
                y: Float(gravityPointsPerSecondSquared.dy / ppm)
            )
        )
        b2World_Step(worldId, Float(dt), substeps)
    }

    func state(for id: String) -> (position: CGPoint, velocity: CGVector)? {
        guard let handle = handlesByID[id] else { return nil }
        let ppm = BubblePhysicsTuning.pointsPerMeter
        let p = b2Body_GetPosition(handle.bodyId)
        let v = b2Body_GetLinearVelocity(handle.bodyId)
        return (
            CGPoint(x: CGFloat(p.x) * ppm, y: CGFloat(p.y) * ppm),
            CGVector(dx: CGFloat(v.x) * ppm, dy: CGFloat(v.y) * ppm)
        )
    }

    func setTransformAndVelocity(id: String, position: CGPoint, velocity: CGVector) {
        guard let handle = handlesByID[id] else { return }
        let ppm = BubblePhysicsTuning.pointsPerMeter
        b2Body_SetTransform(
            handle.bodyId,
            b2Vec2(x: Float(position.x / ppm), y: Float(position.y / ppm)),
            b2MakeRot(0)
        )
        b2Body_SetLinearVelocity(
            handle.bodyId,
            b2Vec2(x: Float(velocity.dx / ppm), y: Float(velocity.dy / ppm))
        )
    }

    struct ParsedHit {
        let idA: String?
        let idB: String?
        let isWallHit: Bool
        let normal: CGVector
        let approachSpeedPoints: CGFloat
    }

    func consumeHitEvents() -> [ParsedHit] {
        let events = b2World_GetContactEvents(worldId)
        guard events.hitCount > 0, let ptr = events.hitEvents else { return [] }
        let ppm = BubblePhysicsTuning.pointsPerMeter
        var hits: [ParsedHit] = []
        hits.reserveCapacity(Int(events.hitCount))
        for i in 0..<Int(events.hitCount) {
            let ev = ptr[i]
            let keyA = b2StoreShapeId(ev.shapeIdA)
            let keyB = b2StoreShapeId(ev.shapeIdB)
            let isWall = wallShapeIds.contains(keyA) || wallShapeIds.contains(keyB)
            hits.append(ParsedHit(
                idA: idByShapeKey[keyA],
                idB: idByShapeKey[keyB],
                isWallHit: isWall,
                normal: CGVector(dx: CGFloat(ev.normal.x), dy: CGFloat(ev.normal.y)),
                approachSpeedPoints: CGFloat(ev.approachSpeed) * ppm
            ))
        }
        return hits
    }
}

// MARK: - Physics World

/// Deterministic 2D physics simulation for desktop bubbles powered by Box2D v3.1.1 (`CBox2D`).
struct BubblePhysicsWorld {
    static let flickWindow: TimeInterval = 0.065
    /// Cursor pause longer than this before mouse-up decays flick velocity so careful placement never flings.
    static let holdStillThreshold: TimeInterval = 0.048
    static let holdStillFullDecay: TimeInterval = 0.105

    struct PointerSample: Equatable {
        var time: TimeInterval
        var position: CGPoint
    }

    private(set) var bodies: [BubbleBody] = []
    private(set) var pointerSamples: [PointerSample] = []
    private var simulation = Box2DSimulation()

    init(bodies: [BubbleBody] = []) {
        self.bodies = bodies
    }

    private mutating func ensureUniqueSimulation() {
        if !isKnownUniquelyReferenced(&simulation) {
            simulation = Box2DSimulation()
        }
    }

    // MARK: Body Management

    var ids: [String] { bodies.map(\.id) }

    func body(id: String) -> BubbleBody? {
        bodies.first { $0.id == id }
    }

    mutating func upsert(_ body: BubbleBody) {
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

    mutating func wakeAll() {
        for idx in bodies.indices {
            bodies[idx].restingFrames = 0
        }
    }

    mutating func setLocked(id: String, locked: Bool) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        guard bodies[idx].isLocked != locked else { return }
        bodies[idx].isLocked = locked
        if locked {
            bodies[idx].velocity = .zero
            bodies[idx].restingFrames = 0
        } else {
            bodies[idx].restingFrames = 0
            wakeAll()
        }
    }

    var totalKineticEnergy: CGFloat {
        bodies.reduce(0) { acc, b in
            acc + 0.5 * b.mass * b.speed * b.speed
        }
    }

    // MARK: Drag & Flick Gesture Tracking

    mutating func beginDrag(id: String, at point: CGPoint, time: TimeInterval = 0) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        bodies[idx].isDragging = true
        bodies[idx].velocity = .zero
        bodies[idx].pointerVelocity = .zero
        bodies[idx].lastDragPosition = bodies[idx].position
        bodies[idx].restingFrames = 0
        pointerSamples = [PointerSample(time: time, position: point)]
        wakeAll()
    }

    mutating func drag(id: String, to point: CGPoint, time: TimeInterval = 0) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        let prevPos = bodies[idx].position
        if bodies[idx].lastDragPosition == nil {
            bodies[idx].lastDragPosition = prevPos
        }
        pointerSamples.append(PointerSample(time: time, position: point))
        pruneSamples(now: time)

        var measured = Self.computeFlickVelocity(from: pointerSamples, releaseTime: time)
        if measured == .zero, pointerSamples.count >= 2 {
            let lastTwoDt = pointerSamples[pointerSamples.count - 1].time - pointerSamples[pointerSamples.count - 2].time
            if lastTwoDt <= 1e-5 {
                // Zero-timestamp synthetic drag fallback: assume 60 Hz frame spacing
                measured = CGVector(dx: (point.x - prevPos.x) * 60.0, dy: (point.y - prevPos.y) * 60.0)
            }
        }
        bodies[idx].position = point
        bodies[idx].pointerVelocity = Self.clampVector(measured, maxMagnitude: BubblePhysicsTuning.maxFlickSpeed)
        bodies[idx].restingFrames = 0
        wakeAll()
    }

    mutating func endDrag(id: String, time: TimeInterval = 0) {
        guard let idx = bodies.firstIndex(where: { $0.id == id }) else { return }
        var releaseVelocity = Self.computeFlickVelocity(from: pointerSamples, releaseTime: time)
        if releaseVelocity == .zero,
           let last = pointerSamples.last,
           abs(time - last.time) <= 1e-5 {
            releaseVelocity = bodies[idx].pointerVelocity
        }
        releaseVelocity = Self.clampVector(releaseVelocity, maxMagnitude: BubblePhysicsTuning.maxFlickSpeed)
        if hypot(releaseVelocity.dx, releaseVelocity.dy) < BubblePhysicsTuning.sleepSpeed {
            releaseVelocity = .zero
        }
        bodies[idx].isDragging = false
        bodies[idx].velocity = releaseVelocity
        bodies[idx].pointerVelocity = .zero
        bodies[idx].lastDragPosition = nil
        bodies[idx].restingFrames = 0
        pointerSamples.removeAll(keepingCapacity: true)
        wakeAll()
    }

    private mutating func pruneSamples(now: TimeInterval) {
        let cutoff = now - Self.flickWindow * 2.5
        while pointerSamples.count > 2, let oldest = pointerSamples.first, oldest.time < cutoff {
            pointerSamples.removeFirst()
        }
        if pointerSamples.count > 48 {
            pointerSamples.removeFirst(pointerSamples.count - 48)
        }
    }

    /// Computes pointer release/contact velocity (`pt/s`), decaying cleanly to zero
    /// when the user pauses the cursor before releasing so placement is effortless.
    static func computeFlickVelocity(
        from samples: [PointerSample],
        releaseTime: TimeInterval,
        window: TimeInterval = flickWindow
    ) -> CGVector {
        guard samples.count >= 2, let newest = samples.last else { return .zero }

        let pauseDuration = max(0, releaseTime - newest.time)
        if pauseDuration >= holdStillFullDecay {
            return .zero
        }
        let holdFactor: CGFloat
        if pauseDuration <= holdStillThreshold {
            holdFactor = 1.0
        } else {
            holdFactor = CGFloat(1.0 - (pauseDuration - holdStillThreshold) / (holdStillFullDecay - holdStillThreshold))
        }

        var anchor = newest
        for sample in samples.reversed() where newest.time - sample.time <= window {
            anchor = sample
        }

        let rawVector: CGVector
        if newest.time - anchor.time <= 1e-4 {
            let prev = samples[samples.count - 2]
            let dt = newest.time - prev.time
            guard dt > 1e-4 else { return .zero }
            rawVector = CGVector(
                dx: (newest.position.x - prev.position.x) / CGFloat(dt),
                dy: (newest.position.y - prev.position.y) / CGFloat(dt)
            )
        } else {
            let dt = newest.time - anchor.time
            rawVector = CGVector(
                dx: (newest.position.x - anchor.position.x) / CGFloat(dt),
                dy: (newest.position.y - anchor.position.y) / CGFloat(dt)
            )
        }

        return CGVector(dx: rawVector.dx * holdFactor, dy: rawVector.dy * holdFactor)
    }

    // MARK: Idle Sleep Detection

    /// Returns `true` when all bodies have settled and the display link can pause completely.
    func isIdle(settings: BubbleSettings, gravity: CGVector = .zero) -> Bool {
        guard settings.bubblesEnabled else { return true }
        guard !bodies.isEmpty else { return true }
        if bodies.contains(where: \.isDragging) { return false }

        let allSettled = bodies.allSatisfy {
            let neighborSettled = !settings.physicsEnabled || !settings.edgeCohesionEnabled
                || !$0.neighborContacts.contains { $0.gap > 0.35 && $0.strength > 0.02 && $0.strength < 0.98 }
            return $0.speed <= BubblePhysicsTuning.sleepSpeed
                && abs($0.impactSquish) < 0.008
                && abs($0.impactSquishVelocity) < 0.08
                && $0.bounceCooldown <= 0
                && $0.bubbleCollisionCooldown <= 0
                && neighborSettled
                && ($0.adheredEdge != nil || ($0.squish < 0.02 && $0.edgeSquishes.values.allSatisfy { $0 < 0.02 }))
        }
        guard allSettled else { return false }

        if settings.physicsEnabled && settings.gravityEnabled {
            let effectiveGravity = hypot(gravity.dx, gravity.dy)
            if effectiveGravity > 0.015 {
                return bodies.allSatisfy {
                    $0.isLocked || $0.adheredEdge != nil || $0.restingFrames >= BubblePhysicsTuning.gravitySleepFrames
                }
            }
        }
        return true
    }

    // MARK: Simulation Step (Box2D v3.1.1)

    /// Advances the 2D bubble world by `dt` seconds inside `bounds`.
    /// `gravity` is a 2D tilt vector in screen space (`+x` right, `+y` up) where magnitude `0...1` encodes incline.
    mutating func step(
        dt rawDt: TimeInterval,
        bounds: CGRect,
        settings: BubbleSettings,
        gravity: CGVector
    ) {
        guard settings.bubblesEnabled, !bodies.isEmpty else { return }
        let clampedDt = CGFloat(min(max(rawDt, 0), TimeInterval(BubblePhysicsTuning.maxFrameStep)))
        guard clampedDt > 0 else { return }

        ensureUniqueSimulation()

        let startPositions = bodies.map(\.position)
        let activeGravity = (settings.physicsEnabled && settings.gravityEnabled)
            ? Self.clampVector(gravity, maxMagnitude: 1.5)
            : .zero

        // Decrement wall-bounce and bubble-bounce cooldowns
        for idx in bodies.indices {
            if bodies[idx].bounceCooldown > 0 {
                bodies[idx].bounceCooldown = max(0, bodies[idx].bounceCooldown - TimeInterval(clampedDt))
            }
            if bodies[idx].bubbleCollisionCooldown > 0 {
                bodies[idx].bubbleCollisionCooldown = max(0, bodies[idx].bubbleCollisionCooldown - TimeInterval(clampedDt))
            }
        }

        // Capture swept kinematic drag segments
        var dragTargets: [Int: CGPoint] = [:]
        var dragOrigins: [Int: CGPoint] = [:]
        var dragSweepVelocities: [Int: CGVector] = [:]

        for idx in bodies.indices where bodies[idx].isDragging {
            let target = bodies[idx].position
            let origin = bodies[idx].lastDragPosition ?? target
            dragTargets[idx] = target
            dragOrigins[idx] = origin

            let sweptDist = hypot(target.x - origin.x, target.y - origin.y)
            if sweptDist < 0.05 {
                let decay = exp(-35.0 * clampedDt)
                bodies[idx].pointerVelocity.dx *= decay
                bodies[idx].pointerVelocity.dy *= decay
                if hypot(bodies[idx].pointerVelocity.dx, bodies[idx].pointerVelocity.dy) < BubblePhysicsTuning.sleepSpeed {
                    bodies[idx].pointerVelocity = .zero
                }
                dragSweepVelocities[idx] = bodies[idx].pointerVelocity
            } else {
                let geometricSweep = Self.clampVector(
                    CGVector(dx: (target.x - origin.x) / clampedDt, dy: (target.y - origin.y) / clampedDt),
                    maxMagnitude: 12_000.0
                )
                let flickCap = Self.clampVector(geometricSweep, maxMagnitude: BubblePhysicsTuning.maxFlickSpeed)
                if hypot(flickCap.dx, flickCap.dy) > hypot(bodies[idx].pointerVelocity.dx, bodies[idx].pointerVelocity.dy) {
                    bodies[idx].pointerVelocity = flickCap
                }
                dragSweepVelocities[idx] = geometricSweep
            }
        }

        if settings.physicsEnabled {
            separateCoincidentCenters()
            simulation.syncBounds(bounds)
            simulation.syncBodies(bodies)

            // Position kinematic dragged bodies at their sweep origin with exact sweep velocity
            var maxDragSweep: CGFloat = 0
            for (idx, origin) in dragOrigins {
                simulation.prepareKinematicSweep(
                    id: bodies[idx].id,
                    startPosition: origin,
                    velocityPointsPerSecond: dragSweepVelocities[idx] ?? .zero
                )
                if let target = dragTargets[idx] {
                    maxDragSweep = max(maxDragSweep, hypot(target.x - origin.x, target.y - origin.y))
                }
            }

            let gravityAccel = CGVector(
                dx: activeGravity.dx * BubblePhysicsTuning.gravityAcceleration,
                dy: activeGravity.dy * BubblePhysicsTuning.gravityAcceleration
            )
            let miniSteps = maxDragSweep > 18.0 ? min(16, Int(ceil(maxDragSweep / 18.0))) : 1
            let miniDt = clampedDt / CGFloat(miniSteps)
            let miniSubsteps: Int32 = miniSteps > 1 ? 2 : BubblePhysicsTuning.box2DSubsteps
            var hits: [Box2DSimulation.ParsedHit] = []
            for _ in 0..<miniSteps {
                simulation.step(dt: miniDt, gravityPointsPerSecondSquared: gravityAccel, substeps: miniSubsteps)
                hits.append(contentsOf: simulation.consumeHitEvents())
            }

            // Read back Box2D state
            for idx in bodies.indices {
                if let target = dragTargets[idx] {
                    bodies[idx].position = target
                    bodies[idx].lastDragPosition = target
                    simulation.setTransformAndVelocity(id: bodies[idx].id, position: target, velocity: .zero)
                } else if bodies[idx].isLocked {
                    bodies[idx].position = idx < startPositions.count ? startPositions[idx] : bodies[idx].position
                    bodies[idx].velocity = .zero
                    simulation.setTransformAndVelocity(id: bodies[idx].id, position: bodies[idx].position, velocity: .zero)
                } else if let updated = simulation.state(for: bodies[idx].id) {
                    bodies[idx].position = updated.position
                    bodies[idx].velocity = updated.velocity
                }
            }

            // Apply hit reactions: fast border rebound cooldown & basketball-bounce elastic compression
            let idToIndex = Dictionary(uniqueKeysWithValues: bodies.enumerated().map { ($0.element.id, $0.offset) })
            for hit in hits {
                if hit.isWallHit {
                    if let hitID = hit.idA ?? hit.idB, let idx = idToIndex[hitID], !bodies[idx].isDragging, !bodies[idx].isLocked {
                        bodies[idx].adheredEdge = nil
                        bodies[idx].squish = 0
                        bodies[idx].bounceCooldown = BubblePhysicsTuning.bounceCooldownDuration
                        let wallOutward = Self.closestWallOutwardNormal(
                            for: bodies[idx].position,
                            radius: bodies[idx].radius,
                            bounds: bounds
                        )
                        triggerImpactCompression(
                            at: idx,
                            approachSpeed: hit.approachSpeedPoints,
                            outwardNormal: wallOutward,
                            scale: 1.0
                        )
                    }
                } else {
                    let pairDir: CGVector
                    if let aID = hit.idA, let bID = hit.idB,
                       let idxA = idToIndex[aID], let idxB = idToIndex[bID] {
                        let dx = bodies[idxB].position.x - bodies[idxA].position.x
                        let dy = bodies[idxB].position.y - bodies[idxA].position.y
                        let dist = hypot(dx, dy)
                        pairDir = dist > 1e-4 ? CGVector(dx: dx / dist, dy: dy / dist) : hit.normal
                    } else {
                        pairDir = hit.normal
                    }
                    let shouldCoalesce = settings.edgeCohesionEnabled
                        && hit.approachSpeedPoints < BubblePhysicsTuning.bubbleBounceSpeedThreshold
                    if shouldCoalesce {
                        // Sub-threshold impact: absorb Box2D's elastic normal rebound inelastically
                        // while conserving momentum so soft-to-moderate impacts stick together.
                        if let aID = hit.idA, let bID = hit.idB,
                           let idxA = idToIndex[aID], let idxB = idToIndex[bID] {
                            let n = pairDir
                            let vA = bodies[idxA].isDragging
                                ? (dragSweepVelocities[idxA] ?? bodies[idxA].pointerVelocity)
                                : bodies[idxA].velocity
                            let vB = bodies[idxB].isDragging
                                ? (dragSweepVelocities[idxB] ?? bodies[idxB].pointerVelocity)
                                : bodies[idxB].velocity
                            let relVn = (vB.dx - vA.dx) * n.dx + (vB.dy - vA.dy) * n.dy
                            if relVn > 0 {
                                let invA = bodies[idxA].inverseMass
                                let invB = bodies[idxB].inverseMass
                                let invSum = invA + invB
                                if invSum > 0 {
                                    if !bodies[idxA].isDragging && !bodies[idxA].isLocked {
                                        bodies[idxA].velocity.dx += n.dx * relVn * (invA / invSum)
                                        bodies[idxA].velocity.dy += n.dy * relVn * (invA / invSum)
                                    }
                                    if !bodies[idxB].isDragging && !bodies[idxB].isLocked {
                                        bodies[idxB].velocity.dx -= n.dx * relVn * (invB / invSum)
                                        bodies[idxB].velocity.dy -= n.dy * relVn * (invB / invSum)
                                    }
                                }
                            }
                            triggerImpactCompression(
                                at: idxA,
                                approachSpeed: hit.approachSpeedPoints,
                                outwardNormal: pairDir,
                                scale: 0.65
                            )
                            triggerImpactCompression(
                                at: idxB,
                                approachSpeed: hit.approachSpeedPoints,
                                outwardNormal: CGVector(dx: -pairDir.dx, dy: -pairDir.dy),
                                scale: 0.65
                            )
                        }
                    } else {
                        let triggersCooldown = settings.edgeCohesionEnabled
                            ? (hit.approachSpeedPoints >= BubblePhysicsTuning.bubbleBounceSpeedThreshold)
                            : (hit.approachSpeedPoints > 90.0)
                        if let aID = hit.idA, let idxA = idToIndex[aID] {
                            triggerImpactCompression(
                                at: idxA,
                                approachSpeed: hit.approachSpeedPoints,
                                outwardNormal: pairDir,
                                scale: 1.0
                            )
                            if triggersCooldown && !bodies[idxA].isDragging && !bodies[idxA].isLocked {
                                bodies[idxA].bubbleCollisionCooldown = max(
                                    bodies[idxA].bubbleCollisionCooldown,
                                    BubblePhysicsTuning.bubbleBounceCooldown
                                )
                            }
                        }
                        if let bID = hit.idB, let idxB = idToIndex[bID] {
                            triggerImpactCompression(
                                at: idxB,
                                approachSpeed: hit.approachSpeedPoints,
                                outwardNormal: CGVector(dx: -pairDir.dx, dy: -pairDir.dy),
                                scale: 1.0
                            )
                            if triggersCooldown && !bodies[idxB].isDragging && !bodies[idxB].isLocked {
                                bodies[idxB].bubbleCollisionCooldown = max(
                                    bodies[idxB].bubbleCollisionCooldown,
                                    BubblePhysicsTuning.bubbleBounceCooldown
                                )
                            }
                        }
                    }
                }
            }

            clampPositionsToBounds(bounds: bounds, triggerBounceCooldown: true)
        } else {
            for idx in bodies.indices where !bodies[idx].isDragging {
                bodies[idx].velocity = .zero
            }
            for (idx, target) in dragTargets {
                bodies[idx].position = target
                bodies[idx].lastDragPosition = target
            }
            clampPositionsToBounds(bounds: bounds, triggerBounceCooldown: false)
        }

        if settings.edgeCohesionEnabled {
            applyEdgeCohesion(dt: clampedDt, bounds: bounds, settings: settings, gravity: activeGravity)
            applyBubbleCohesion(dt: clampedDt, bounds: bounds, settings: settings)
            if settings.physicsEnabled {
                resolvePostCohesionCircleOverlap(bounds: bounds)
            }
        } else {
            for idx in bodies.indices {
                bodies[idx].adheredEdge = nil
                bodies[idx].squish *= exp(-18.0 * clampedDt)
                if bodies[idx].squish < 0.005 { bodies[idx].squish = 0 }
                bodies[idx].edgeSquishes.removeAll(keepingCapacity: true)
                bodies[idx].neighborContacts.removeAll(keepingCapacity: true)
            }
        }

        sanitizeAndTrackRest(
            previousPositions: startPositions,
            dt: clampedDt,
            bounds: bounds,
            gravity: activeGravity
        )
    }

    // MARK: Coincident Separation & Bounds Safety

    private mutating func separateCoincidentCenters() {
        guard bodies.count > 1 else { return }
        for i in 0..<(bodies.count - 1) {
            for j in (i + 1)..<bodies.count {
                let dx = bodies[j].position.x - bodies[i].position.x
                let dy = bodies[j].position.y - bodies[i].position.y
                if hypot(dx, dy) < 0.1 {
                    let seed = (bodies[i].id + ":" + bodies[j].id).unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                    let angle = CGFloat(abs(seed) % 360) * .pi / 180.0
                    let nudge: CGFloat = 0.35
                    if !bodies[i].isDragging && !bodies[i].isLocked {
                        bodies[i].position.x -= cos(angle) * nudge
                        bodies[i].position.y -= sin(angle) * nudge
                    }
                    if !bodies[j].isDragging && !bodies[j].isLocked {
                        bodies[j].position.x += cos(angle) * nudge
                        bodies[j].position.y += sin(angle) * nudge
                    }
                }
            }
        }
    }

    private mutating func resolvePostCohesionCircleOverlap(bounds: CGRect) {
        guard bodies.count > 1 else { return }
        for i in 0..<(bodies.count - 1) {
            for j in (i + 1)..<bodies.count {
                var a = bodies[i]
                var b = bodies[j]
                let dx = b.position.x - a.position.x
                let dy = b.position.y - a.position.y
                let dist = hypot(dx, dy)
                let minDist = a.radius + b.radius
                guard dist < minDist else { continue }

                let invA = a.inverseMass
                let invB = b.inverseMass
                let invSum = invA + invB
                guard invSum > 0 else { continue }

                let normal: CGVector
                if dist > 1e-4 {
                    normal = CGVector(dx: dx / dist, dy: dy / dist)
                } else {
                    let seed = (a.id + ":" + b.id).unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                    let angle = CGFloat(abs(seed) % 360) * .pi / 180.0
                    normal = CGVector(dx: cos(angle), dy: sin(angle))
                }

                let overlap = minDist - max(dist, 0)
                a.position.x -= normal.dx * overlap * (invA / invSum)
                a.position.y -= normal.dy * overlap * (invA / invSum)
                b.position.x += normal.dx * overlap * (invB / invSum)
                b.position.y += normal.dy * overlap * (invB / invSum)
                bodies[i] = a
                bodies[j] = b
            }
        }
        clampPositionsToBounds(bounds: bounds, triggerBounceCooldown: false)
    }

    private mutating func clampPositionsToBounds(bounds: CGRect, triggerBounceCooldown: Bool) {
        for idx in bodies.indices {
            let r = bodies[idx].radius
            let minX = bounds.minX + r
            let maxX = bounds.maxX - r
            let minY = bounds.minY + r
            let maxY = bounds.maxY - r

            var pos = bodies[idx].position
            var hitHorizontalWall = false
            var hitVerticalWall = false
            if maxX >= minX {
                if pos.x < minX {
                    pos.x = minX
                    hitHorizontalWall = true
                } else if pos.x > maxX {
                    pos.x = maxX
                    hitHorizontalWall = true
                }
            } else {
                pos.x = bounds.midX
            }
            if maxY >= minY {
                if pos.y < minY {
                    pos.y = minY
                    hitVerticalWall = true
                } else if pos.y > maxY {
                    pos.y = maxY
                    hitVerticalWall = true
                }
            } else {
                pos.y = bounds.midY
            }
            bodies[idx].position = pos
            let bouncedHorizontally = hitHorizontalWall && abs(bodies[idx].velocity.dx) > 60
            let bouncedVertically = hitVerticalWall && abs(bodies[idx].velocity.dy) > 60
            if triggerBounceCooldown && !bodies[idx].isDragging && (bouncedHorizontally || bouncedVertically) {
                bodies[idx].bounceCooldown = max(bodies[idx].bounceCooldown, BubblePhysicsTuning.bounceCooldownDuration)
                bodies[idx].adheredEdge = nil
                bodies[idx].squish = 0
            }
        }
    }

    // MARK: Non-Trapping Edge Cohesion

    private mutating func applyEdgeCohesion(
        dt: CGFloat,
        bounds: CGRect,
        settings: BubbleSettings,
        gravity: CGVector
    ) {
        let band = BubblePhysicsTuning.cohesionBand
        let adhereThreshold = BubblePhysicsTuning.adhesionDistance
        let breakaway = BubblePhysicsTuning.breakawayDistance

        for idx in bodies.indices {
            var body = bodies[idx]
            let r = body.radius
            let edgeGaps: [(BubbleEdge, CGFloat)] = [
                (.left, body.position.x - (bounds.minX + r)),
                (.right, (bounds.maxX - r) - body.position.x),
                (.bottom, body.position.y - (bounds.minY + r)),
                (.top, (bounds.maxY - r) - body.position.y)
            ]
            func gap(for edge: BubbleEdge) -> CGFloat {
                edgeGaps.first { $0.0 == edge }?.1 ?? .infinity
            }

            // Dragged bubble: follow cursor directly, smoothly easing meniscus squish & snap-off recoil
            if body.isDragging {
                let prevEdgeSquishes = body.edgeSquishes
                let prevSquish = body.squish
                let dragBand = band * 0.85

                if let currentEdge = body.adheredEdge {
                    let currentGap = gap(for: currentEdge)
                    if currentGap > breakaway {
                        body.adheredEdge = nil
                        body.squish = 0
                        if prevSquish > 0.12 {
                            let inward = currentEdge.inwardNormal
                            let recoil = min(0.28, prevSquish * 0.24)
                            if recoil > body.impactSquish {
                                body.impactSquish = recoil
                                body.impactSquishVelocity = max(body.impactSquishVelocity, recoil * 6.0)
                                body.impactNormal = inward
                                body.impactAngle = atan2(inward.dy, inward.dx)
                            }
                        }
                    } else {
                        let t = min(max(1.0 - max(0, currentGap) / breakaway, 0), 1)
                        let target = Self.smoothstep(0, 1, pow(t, 0.78))
                        let blend = 1.0 - exp(-24.0 * dt)
                        body.squish += (target - body.squish) * blend
                    }
                } else if let nearest = edgeGaps.min(by: { $0.1 < $1.1 }), nearest.1 <= dragBand {
                    if nearest.1 <= adhereThreshold {
                        body.adheredEdge = nearest.0
                    }
                    let t = min(max(1.0 - max(0, nearest.1) / dragBand, 0), 1)
                    let target = Self.smoothstep(0, 1, t) * (nearest.1 <= adhereThreshold ? 0.95 : 0.78)
                    let blend = 1.0 - exp(-22.0 * dt)
                    body.squish += (target - body.squish) * blend
                } else {
                    body.squish *= exp(-22.0 * dt)
                    if body.squish < 0.005 { body.squish = 0 }
                }

                var nextEdgeSquishes: [BubbleEdge: CGFloat] = [:]
                for (edge, edgeGap) in edgeGaps {
                    let prevVal = prevEdgeSquishes[edge] ?? 0
                    if edge == body.adheredEdge {
                        if body.squish >= 0.01 { nextEdgeSquishes[edge] = body.squish }
                    } else if edgeGap <= dragBand {
                        let t = min(max(1.0 - max(0, edgeGap) / dragBand, 0), 1)
                        let target = Self.smoothstep(0, 1, t) * (edgeGap <= adhereThreshold ? 0.92 : 0.72)
                        let blend = 1.0 - exp(-22.0 * dt)
                        let updated = prevVal + (target - prevVal) * blend
                        if updated >= 0.01 { nextEdgeSquishes[edge] = updated }
                    } else if prevVal > 0.01 {
                        let decayed = prevVal * exp(-22.0 * dt)
                        if decayed >= 0.01 { nextEdgeSquishes[edge] = decayed }
                    }
                }
                body.edgeSquishes = nextEdgeSquishes
                bodies[idx] = body
                continue
            }

            // Locked (non-dragging) bubble: keep position & velocity frozen while preserving meniscus state
            if body.isLocked {
                body.velocity = .zero
                bodies[idx] = body
                continue
            }

            // Never trap a rebounding bubble during bounce cooldown
            if body.bounceCooldown > 0 {
                body.adheredEdge = nil
                body.squish *= exp(-22.0 * dt)
                if body.squish < 0.005 { body.squish = 0 }
                for edge in Array(body.edgeSquishes.keys) {
                    let decayed = (body.edgeSquishes[edge] ?? 0) * exp(-22.0 * dt)
                    body.edgeSquishes[edge] = decayed >= 0.005 ? decayed : nil
                }
                bodies[idx] = body
                continue
            }

            // Check if an existing adhesion was broken by an inward collision or gravity pull
            if let currentEdge = body.adheredEdge {
                let currentGap = gap(for: currentEdge)
                let inwardN = currentEdge.inwardNormal
                let inwardSpeed = body.velocity.dx * inwardN.dx + body.velocity.dy * inwardN.dy
                let gravityPullInward = gravity.dx * inwardN.dx + gravity.dy * inwardN.dy
                if currentGap > breakaway
                    || inwardSpeed > BubblePhysicsTuning.breakawaySpeed
                    || (settings.physicsEnabled && settings.gravityEnabled && gravityPullInward > 0.22) {
                    body.adheredEdge = nil
                }
            }

            guard let nearest = edgeGaps.min(by: { $0.1 < $1.1 }), nearest.1 <= band else {
                body.squish *= exp(-18.0 * dt)
                if body.squish < 0.008 { body.squish = 0 }
                for edge in Array(body.edgeSquishes.keys) {
                    let decayed = (body.edgeSquishes[edge] ?? 0) * exp(-18.0 * dt)
                    body.edgeSquishes[edge] = decayed >= 0.008 ? decayed : nil
                }
                bodies[idx] = body
                continue
            }

            let edge = nearest.0
            let inwardN = edge.inwardNormal
            let outwardN = CGVector(dx: -inwardN.dx, dy: -inwardN.dy)
            let inwardSpeed = body.velocity.dx * inwardN.dx + body.velocity.dy * inwardN.dy

            // Do not capture fast-moving/rebounding bubbles — only softly kiss slowly resting bubbles
            if body.adheredEdge == nil && abs(inwardSpeed) > BubblePhysicsTuning.cohesionCaptureSpeed {
                body.squish *= exp(-18.0 * dt)
                if body.squish < 0.008 { body.squish = 0 }
                for edgeKey in Array(body.edgeSquishes.keys) {
                    let decayed = (body.edgeSquishes[edgeKey] ?? 0) * exp(-18.0 * dt)
                    body.edgeSquishes[edgeKey] = decayed >= 0.008 ? decayed : nil
                }
                bodies[idx] = body
                continue
            }
            if settings.physicsEnabled && settings.gravityEnabled {
                let gravityAlongInward = gravity.dx * inwardN.dx + gravity.dy * inwardN.dy
                if gravityAlongInward > 0.22 {
                    body.adheredEdge = nil
                    body.squish *= exp(-18.0 * dt)
                    if body.squish < 0.008 { body.squish = 0 }
                    for edgeKey in Array(body.edgeSquishes.keys) {
                        let decayed = (body.edgeSquishes[edgeKey] ?? 0) * exp(-18.0 * dt)
                        body.edgeSquishes[edgeKey] = decayed >= 0.008 ? decayed : nil
                    }
                    bodies[idx] = body
                    continue
                }
            }

            // C1-continuous surface-tension attraction toward the screen edge (zero cliff at band edge)
            let clampedGap = max(0, min(nearest.1, band))
            let u = 1.0 - (clampedGap / band)
            let envelope = Self.smoothstep(0, 1, u)
            let gapTaper = min(clampedGap / 6.0, 1.0)
            let targetApproachSpeed = 72.0 * envelope * gapTaper
            var remainingGap = clampedGap

            if settings.physicsEnabled {
                let targetInwardVel = -targetApproachSpeed
                let velBlend = 1.0 - exp(-(3.5 + 14.5 * envelope) * dt)
                let newInwardVel = inwardSpeed + (targetInwardVel - inwardSpeed) * velBlend
                let deltaInward = newInwardVel - inwardSpeed
                body.velocity.dx += inwardN.dx * deltaInward
                body.velocity.dy += inwardN.dy * deltaInward

                if clampedGap < 0.8 {
                    let seat = clampedGap * (1.0 - exp(-16.0 * dt))
                    body.position.x += outwardN.dx * seat
                    body.position.y += outwardN.dy * seat
                    remainingGap = max(0, clampedGap - seat)
                }
            } else {
                let stepPull = min(
                    clampedGap,
                    targetApproachSpeed * dt + (clampedGap < 0.5 ? clampedGap * (1.0 - exp(-16.0 * dt)) : 0)
                )
                body.position.x += outwardN.dx * stepPull
                body.position.y += outwardN.dy * stepPull
                remainingGap = max(0, clampedGap - stepPull)
                let normalVel = body.velocity.dx * inwardN.dx + body.velocity.dy * inwardN.dy
                body.velocity.dx -= normalVel * inwardN.dx
                body.velocity.dy -= normalVel * inwardN.dy
            }

            // Smooth droplet glide parallel to the edge
            let tangent = CGVector(dx: -inwardN.dy, dy: inwardN.dx)
            let tangentVel = body.velocity.dx * tangent.dx + body.velocity.dy * tangent.dy
            let dampedTangentVel = tangentVel * pow(BubblePhysicsTuning.edgeGlideDamping, dt)
            body.velocity.dx += tangent.dx * (dampedTangentVel - tangentVel)
            body.velocity.dy += tangent.dy * (dampedTangentVel - tangentVel)

            if remainingGap <= adhereThreshold {
                body.adheredEdge = edge
                if remainingGap < 0.35 && body.speed < BubblePhysicsTuning.sleepSpeed {
                    body.velocity = .zero
                }
                let blend = 1.0 - exp(-16.0 * dt)
                body.squish += (1.0 - body.squish) * blend
            } else {
                let targetSquish = Self.smoothstep(0, 1, 1.0 - remainingGap / band) * 0.65
                let blend = 1.0 - exp(-14.0 * dt)
                body.squish += (targetSquish - body.squish) * blend
            }

            // Populate multi-edge meniscus map (picks closer horizontal & closer vertical edge for corners)
            let prevEdgeSquishes = body.edgeSquishes
            var nextEdgeSquishes: [BubbleEdge: CGFloat] = [:]
            if body.squish >= 0.01 {
                nextEdgeSquishes[edge] = body.squish
            }
            let horizEdge: (BubbleEdge, CGFloat) = edgeGaps[0].1 <= edgeGaps[1].1 ? edgeGaps[0] : edgeGaps[1]
            let vertEdge: (BubbleEdge, CGFloat) = edgeGaps[2].1 <= edgeGaps[3].1 ? edgeGaps[2] : edgeGaps[3]
            for (candEdge, candGap) in [horizEdge, vertEdge] where candEdge != edge {
                let candInward = candEdge.inwardNormal
                let candOutward = CGVector(dx: -candInward.dx, dy: -candInward.dy)
                let candInwardVel = body.velocity.dx * candInward.dx + body.velocity.dy * candInward.dy
                let prevVal = prevEdgeSquishes[candEdge] ?? 0
                let gravityPullsAway = settings.physicsEnabled && settings.gravityEnabled
                    && (gravity.dx * candInward.dx + gravity.dy * candInward.dy) > 0.22
                if !gravityPullsAway && candGap <= band && (prevVal > 0.01 || abs(candInwardVel) <= BubblePhysicsTuning.cohesionCaptureSpeed) {
                    let cGap = max(0, min(candGap, band))
                    let cU = 1.0 - (cGap / band)
                    let cEnvelope = Self.smoothstep(0, 1, cU)
                    let cTargetApproach = 72.0 * cEnvelope * min(cGap / 6.0, 1.0)
                    var cRem = cGap

                    if settings.physicsEnabled {
                        let cVelBlend = 1.0 - exp(-(3.5 + 14.5 * cEnvelope) * dt)
                        let cNewVel = candInwardVel + (-cTargetApproach - candInwardVel) * cVelBlend
                        let cDelta = cNewVel - candInwardVel
                        body.velocity.dx += candInward.dx * cDelta
                        body.velocity.dy += candInward.dy * cDelta
                        if cGap < 0.8 {
                            let cSeat = cGap * (1.0 - exp(-16.0 * dt))
                            body.position.x += candOutward.dx * cSeat
                            body.position.y += candOutward.dy * cSeat
                            cRem = max(0, cGap - cSeat)
                        }
                    } else {
                        let cPull = min(
                            cGap,
                            cTargetApproach * dt + (cGap < 0.5 ? cGap * (1.0 - exp(-16.0 * dt)) : 0)
                        )
                        body.position.x += candOutward.dx * cPull
                        body.position.y += candOutward.dy * cPull
                        cRem = max(0, cGap - cPull)
                        let cNormVel = body.velocity.dx * candInward.dx + body.velocity.dy * candInward.dy
                        body.velocity.dx -= cNormVel * candInward.dx
                        body.velocity.dy -= cNormVel * candInward.dy
                    }

                    let target: CGFloat = cRem <= adhereThreshold
                        ? 1.0
                        : Self.smoothstep(0, 1, 1.0 - cRem / band) * 0.65
                    let blend = 1.0 - exp(-16.0 * dt)
                    let updated = prevVal + (target - prevVal) * blend
                    if updated >= 0.01 {
                        nextEdgeSquishes[candEdge] = updated
                    }
                } else if prevVal > 0.01 {
                    let decayed = prevVal * exp(-18.0 * dt)
                    if decayed >= 0.01 { nextEdgeSquishes[candEdge] = decayed }
                }
            }
            body.edgeSquishes = nextEdgeSquishes

            bodies[idx] = body
        }
    }

    // MARK: Bubble-to-Bubble Surface Tension Cohesion

    private mutating func applyBubbleCohesion(
        dt: CGFloat,
        bounds: CGRect,
        settings: BubbleSettings
    ) {
        let prevStrengths: [[String: CGFloat]] = bodies.map { body in
            Dictionary(uniqueKeysWithValues: body.neighborContacts.map { ($0.partnerID, $0.strength) })
        }
        for idx in bodies.indices {
            bodies[idx].neighborContacts.removeAll(keepingCapacity: true)
        }
        guard bodies.count > 1 else { return }

        let band = BubblePhysicsTuning.bubbleCohesionBand
        let breakaway = BubblePhysicsTuning.bubbleCohesionBreakaway
        let captureSpeed = BubblePhysicsTuning.bubbleCohesionCaptureSpeed

        for i in 0..<(bodies.count - 1) {
            for j in (i + 1)..<bodies.count {
                var a = bodies[i]
                var b = bodies[j]
                if a.bubbleCollisionCooldown > 0 || b.bubbleCollisionCooldown > 0 {
                    continue
                }

                let dx = b.position.x - a.position.x
                let dy = b.position.y - a.position.y
                let dist = hypot(dx, dy)
                let minDist = a.radius + b.radius
                let gap = dist - minDist
                let prevStrength = max(prevStrengths[i][b.id] ?? 0, prevStrengths[j][a.id] ?? 0)

                let normal: CGVector
                if dist > 1e-4 {
                    normal = CGVector(dx: dx / dist, dy: dy / dist)
                } else {
                    let seed = (a.id + ":" + b.id).unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                    let angle = CGFloat(abs(seed) % 360) * .pi / 180.0
                    normal = CGVector(dx: cos(angle), dy: sin(angle))
                }

                // Relative normal velocity (> 0 separating, < 0 approaching)
                let relVn = (b.velocity.dx - a.velocity.dx) * normal.dx + (b.velocity.dy - a.velocity.dy) * normal.dy

                func applySnapRecoilIfNeeded() {
                    guard prevStrength > 0.15 else { return }
                    let recoil = min(0.24, prevStrength * 0.22)
                    let axis = atan2(normal.dy, normal.dx)
                    if recoil > a.impactSquish {
                        a.impactSquish = recoil
                        a.impactSquishVelocity = max(a.impactSquishVelocity, recoil * 6.0)
                        a.impactNormal = normal
                        a.impactAngle = axis
                    }
                    if recoil > b.impactSquish {
                        b.impactSquish = recoil
                        b.impactSquishVelocity = max(b.impactSquishVelocity, recoil * 6.0)
                        b.impactNormal = CGVector(dx: -normal.dx, dy: -normal.dy)
                        b.impactAngle = axis
                    }
                    bodies[i] = a
                    bodies[j] = b
                }

                if gap > breakaway {
                    applySnapRecoilIfNeeded()
                    continue
                }

                if prevStrength <= 0.01 {
                    if gap > band { continue }
                    if abs(relVn) > captureSpeed && !(gap <= 2.5 && relVn < 25.0) { continue }
                } else if relVn > BubblePhysicsTuning.bubbleCohesionBreakawaySpeed {
                    applySnapRecoilIfNeeded()
                    continue
                }

                var remainingGap = max(0, gap)
                if settings.physicsEnabled {
                    let invA = a.inverseMass
                    let invB = b.inverseMass
                    let invSum = invA + invB

                    if !a.isDragging && !a.isLocked && !b.isDragging && !b.isLocked && invSum > 0 {
                        let clampedGap = max(0, min(gap, breakaway))
                        let activeBand = prevStrength > 0.01 ? breakaway : band
                        let u = min(max(1.0 - clampedGap / activeBand, 0), 1)
                        let envelope = Self.smoothstep(0, 1, u)
                        let targetClosingSpeed = 68.0 * envelope * min(clampedGap / 6.0, 1.0)
                        let targetRelVn = -targetClosingSpeed
                        let velBlend = 1.0 - exp(-(4.0 + 14.0 * envelope) * dt)
                        let deltaVn = (targetRelVn - relVn) * velBlend

                        a.velocity.dx -= normal.dx * deltaVn * (invA / invSum)
                        a.velocity.dy -= normal.dy * deltaVn * (invA / invSum)
                        b.velocity.dx += normal.dx * deltaVn * (invB / invSum)
                        b.velocity.dy += normal.dy * deltaVn * (invB / invSum)

                        if remainingGap > 0.05 && remainingGap < 0.8 {
                            let seat = remainingGap * (1.0 - exp(-16.0 * dt))
                            a.position.x += normal.dx * seat * (invA / invSum)
                            a.position.y += normal.dy * seat * (invA / invSum)
                            b.position.x -= normal.dx * seat * (invB / invSum)
                            b.position.y -= normal.dy * seat * (invB / invSum)
                            remainingGap = max(0, remainingGap - seat)
                        }

                        if remainingGap < 0.35 && abs(relVn + deltaVn) < BubblePhysicsTuning.sleepSpeed {
                            let postRelVn = (b.velocity.dx - a.velocity.dx) * normal.dx + (b.velocity.dy - a.velocity.dy) * normal.dy
                            a.velocity.dx += normal.dx * postRelVn * (invA / invSum)
                            a.velocity.dy += normal.dy * postRelVn * (invA / invSum)
                            b.velocity.dx -= normal.dx * postRelVn * (invB / invSum)
                            b.velocity.dy -= normal.dy * postRelVn * (invB / invSum)
                        }
                    } else if a.isDragging != b.isDragging && prevStrength > 0.05 && gap > 0.5 && gap < breakaway {
                        // Gentle elastic meniscus tug onto the free bubble before bridge pinches off
                        let stretchFrac = min(max(gap / breakaway, 0), 1)
                        let tugBell = sin(.pi * stretchFrac)
                        let tugAccel = 180.0 * prevStrength * tugBell
                        if a.isDragging && !b.isLocked {
                            b.velocity.dx -= normal.dx * tugAccel * dt
                            b.velocity.dy -= normal.dy * tugAccel * dt
                        } else if b.isDragging && !a.isLocked {
                            a.velocity.dx += normal.dx * tugAccel * dt
                            a.velocity.dy += normal.dy * tugAccel * dt
                        }
                    }
                }

                let targetStrength: CGFloat
                if prevStrength > 0.01 {
                    let u = min(max(1.0 - max(0, remainingGap) / breakaway, 0), 1)
                    targetStrength = Self.smoothstep(0, 1, pow(u, 0.72))
                } else {
                    let u = min(max(1.0 - max(0, remainingGap) / band, 0), 1)
                    targetStrength = Self.smoothstep(0, 1, u)
                }

                let blend = 1.0 - exp(-18.0 * dt)
                var strength = prevStrength + (targetStrength - prevStrength) * blend
                if targetStrength >= 0.999 && strength >= 0.99 {
                    strength = 1.0
                } else if strength < 0.01 && targetStrength < 0.01 {
                    strength = 0
                }

                if strength >= 0.01 {
                    a.neighborContacts.append(
                        BubbleNeighborContact(
                            partnerID: b.id,
                            normal: normal,
                            gap: remainingGap,
                            strength: strength,
                            partnerRadius: b.radius
                        )
                    )
                    b.neighborContacts.append(
                        BubbleNeighborContact(
                            partnerID: a.id,
                            normal: CGVector(dx: -normal.dx, dy: -normal.dy),
                            gap: remainingGap,
                            strength: strength,
                            partnerRadius: a.radius
                        )
                    )
                    bodies[i] = a
                    bodies[j] = b
                } else {
                    bodies[i] = a
                    bodies[j] = b
                }
            }
        }
    }

    // MARK: Impact Compression & Sleep Bookkeeping

    private mutating func triggerImpactCompression(
        at index: Int,
        approachSpeed: CGFloat,
        outwardNormal: CGVector,
        scale: CGFloat = 1.0
    ) {
        guard index < bodies.count, !bodies[index].isLocked else { return }
        guard approachSpeed >= BubblePhysicsTuning.impactMinApproachSpeed else { return }
        let normMag = hypot(outwardNormal.dx, outwardNormal.dy)
        guard normMag > 1e-4 else { return }
        let n = CGVector(dx: outwardNormal.dx / normMag, dy: outwardNormal.dy / normMag)

        let amp = min(1.0, pow(approachSpeed / BubblePhysicsTuning.impactReferenceSpeed, 0.72)) * scale
        let initSquish = 0.48 * amp
        let initVel = 16.5 * amp

        if initSquish >= bodies[index].impactSquish * 0.85 || abs(bodies[index].impactSquish) < 0.05 {
            bodies[index].impactSquish = max(bodies[index].impactSquish, initSquish)
            bodies[index].impactSquishVelocity = max(bodies[index].impactSquishVelocity, initVel)
            bodies[index].impactNormal = n
            bodies[index].impactAngle = atan2(n.dy, n.dx)
        }
    }

    private static func closestWallOutwardNormal(
        for position: CGPoint,
        radius: CGFloat,
        bounds: CGRect
    ) -> CGVector {
        let candidates: [(CGFloat, CGVector)] = [
            (abs((position.x - radius) - bounds.minX), CGVector(dx: -1, dy: 0)),
            (abs(bounds.maxX - (position.x + radius)), CGVector(dx: 1, dy: 0)),
            (abs((position.y - radius) - bounds.minY), CGVector(dx: 0, dy: -1)),
            (abs(bounds.maxY - (position.y + radius)), CGVector(dx: 0, dy: 1))
        ]
        return candidates.min(by: { $0.0 < $1.0 })?.1 ?? CGVector(dx: 1, dy: 0)
    }

    private mutating func sanitizeAndTrackRest(
        previousPositions: [CGPoint],
        dt: CGFloat,
        bounds: CGRect,
        gravity: CGVector
    ) {
        let maxSpeed = BubblePhysicsTuning.maxSpeed
        let gMag = hypot(gravity.dx, gravity.dy)
        let gravityDir = gMag > 0.015
            ? CGVector(dx: gravity.dx / gMag, dy: gravity.dy / gMag)
            : .zero

        let snapshot = bodies

        for idx in bodies.indices {
            if !bodies[idx].position.x.isFinite || !bodies[idx].position.y.isFinite {
                bodies[idx].position = idx < previousPositions.count ? previousPositions[idx] : .zero
                bodies[idx].velocity = .zero
            }

            // Basketball-bounce damped harmonic oscillator (2-substep semi-implicit Euler)
            if abs(bodies[idx].impactSquish) > 1e-5 || abs(bodies[idx].impactSquishVelocity) > 1e-5 {
                let omega = BubblePhysicsTuning.impactSpringOmega
                let zeta = BubblePhysicsTuning.impactSpringDamping
                let subDt = dt * 0.5
                var x = bodies[idx].impactSquish
                var v = bodies[idx].impactSquishVelocity
                for _ in 0..<2 {
                    let accel = -(omega * omega) * x - (2.0 * zeta * omega) * v
                    v += accel * subDt
                    x += v * subDt
                }
                if abs(x) < 0.006 && abs(v) < 0.08 {
                    x = 0
                    v = 0
                    bodies[idx].impactNormal = .zero
                } else {
                    x = min(max(x, -0.45), 1.0)
                }
                bodies[idx].impactSquish = x
                bodies[idx].impactSquishVelocity = v
            }

            if bodies[idx].isLocked && !bodies[idx].isDragging {
                bodies[idx].velocity = .zero
                bodies[idx].restingFrames = 0
                continue
            }

            guard !bodies[idx].isDragging else { continue }

            let spd = bodies[idx].speed
            if !spd.isFinite {
                bodies[idx].velocity = .zero
            } else if spd > maxSpeed {
                let scale = maxSpeed / spd
                bodies[idx].velocity.dx *= scale
                bodies[idx].velocity.dy *= scale
            }

            let moved: CGFloat = idx < previousPositions.count
                ? hypot(bodies[idx].position.x - previousPositions[idx].x, bodies[idx].position.y - previousPositions[idx].y)
                : spd * dt

            if gMag <= 0.015 {
                if spd <= BubblePhysicsTuning.sleepSpeed && moved < 0.25 {
                    bodies[idx].restingFrames = min(bodies[idx].restingFrames + 1, 1000)
                    if bodies[idx].restingFrames >= 6 {
                        bodies[idx].velocity = .zero
                    }
                } else {
                    bodies[idx].restingFrames = 0
                }
            } else {
                let supported = isSupportedAlongGravity(
                    index: idx,
                    bodies: snapshot,
                    bounds: bounds,
                    gravityDir: gravityDir
                )
                if supported && spd <= BubblePhysicsTuning.sleepSpeed * 2.0 && moved < 0.20 {
                    bodies[idx].restingFrames = min(bodies[idx].restingFrames + 1, 1000)
                    if bodies[idx].restingFrames >= 10 {
                        bodies[idx].velocity = .zero
                    }
                } else {
                    bodies[idx].restingFrames = 0
                }
            }
        }
    }

    /// Checks whether body `index` is genuinely resting against a wall, edge adhesion, or another bubble
    /// along the active `gravityDir` vector, so gently tilting free bubbles never prematurely freeze.
    private func isSupportedAlongGravity(
        index: Int,
        bodies: [BubbleBody],
        bounds: CGRect,
        gravityDir: CGVector
    ) -> Bool {
        let body = bodies[index]
        if body.adheredEdge != nil { return true }

        let r = body.radius
        let tolerance: CGFloat = 1.5
        if gravityDir.dx < -0.05 && body.position.x - (bounds.minX + r) <= tolerance { return true }
        if gravityDir.dx > 0.05 && (bounds.maxX - r) - body.position.x <= tolerance { return true }
        if gravityDir.dy < -0.05 && body.position.y - (bounds.minY + r) <= tolerance { return true }
        if gravityDir.dy > 0.05 && (bounds.maxY - r) - body.position.y <= tolerance { return true }

        for otherIdx in bodies.indices where otherIdx != index {
            let other = bodies[otherIdx]
            let dx = other.position.x - body.position.x
            let dy = other.position.y - body.position.y
            let dist = hypot(dx, dy)
            if dist <= body.radius + other.radius + 2.0 {
                let dot = dx * gravityDir.dx + dy * gravityDir.dy
                if dot > 0 { return true }
            }
        }
        return false
    }

    private static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let span = edge1 - edge0
        guard abs(span) > 1e-6 else { return x >= edge1 ? 1 : 0 }
        let t = min(max((x - edge0) / span, 0), 1)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func clampVector(_ v: CGVector, maxMagnitude: CGFloat) -> CGVector {
        guard v.dx.isFinite, v.dy.isFinite else { return .zero }
        let mag = hypot(v.dx, v.dy)
        guard mag > maxMagnitude, mag > 0 else { return v }
        let scale = maxMagnitude / mag
        return CGVector(dx: v.dx * scale, dy: v.dy * scale)
    }

    // MARK: Non-Overlapping Placement

    /// Computes a tidy initial desktop position near the top-right corner of `bounds`,
    /// avoiding overlap with already placed bubbles whenever space permits.
    static func restingPosition(
        index: Int,
        radius: CGFloat,
        bounds: CGRect,
        existing: [BubbleBody] = []
    ) -> CGPoint {
        let inset: CGFloat = 28.0
        let spacing: CGFloat = radius * 2.0 + 18.0
        let usableWidth = max(1, bounds.width - inset * 2 - radius * 2)
        let columns = max(1, Int(floor(usableWidth / spacing)) + 1)

        for candidateIdx in index..<(index + 36) {
            let col = candidateIdx % columns
            let row = candidateIdx / columns
            let rawX = bounds.maxX - inset - radius - CGFloat(col) * spacing
            let rawY = bounds.maxY - inset - radius - CGFloat(row) * spacing
            let clamped = CGPoint(
                x: min(max(rawX, bounds.minX + radius + 2), bounds.maxX - radius - 2),
                y: min(max(rawY, bounds.minY + radius + 2), bounds.maxY - radius - 2)
            )
            let overlaps = existing.contains { other in
                hypot(other.position.x - clamped.x, other.position.y - clamped.y) < (other.radius + radius + 8)
            }
            if !overlaps {
                return clamped
            }
        }

        let col = max(0, index) % columns
        let row = max(0, index) / columns
        return CGPoint(
            x: min(max(bounds.maxX - inset - radius - CGFloat(col) * spacing, bounds.minX + radius + 2), bounds.maxX - radius - 2),
            y: min(max(bounds.maxY - inset - radius - CGFloat(row) * spacing, bounds.minY + radius + 2), bounds.maxY - radius - 2)
        )
    }
}
