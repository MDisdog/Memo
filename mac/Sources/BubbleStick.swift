import CoreGraphics
import Foundation

// MARK: - Wooden Stick State Machine

enum WoodenStickPhase: Equatable {
    case idle
    case charging(startTime: TimeInterval)
    case flying
    case piercing(entryID: String, elapsed: TimeInterval)
    case deflecting(entryID: String, elapsed: TimeInterval)
    case returning(elapsed: TimeInterval)
}

enum StickStepEvent: Equatable {
    case none
    case armed
    case pierced(entryID: String, impactPoint: CGPoint, impactDirection: CGVector)
    case deflected(entryID: String, impactPoint: CGPoint, impactDirection: CGVector)
}

/// Interactive desktop wooden stick resting in the top-left corner.
/// Holding (long-press) arms the stick and dragging aims manually (no auto-lock);
/// releasing launches it across the desktop to pierce any bubble in its path.
struct WoodenStickModel: Equatable {
    static let length: CGFloat = 96.0
    static let shaftRadius: CGFloat = 3.8
    static let hitPadding: CGFloat = 22.0
    static let restAngle: CGFloat = -0.68
    static let armHoldDuration: TimeInterval = 0.22
    static let manualAimArmDuration: TimeInterval = 0.12
    static let fullChargeDuration: TimeInterval = 0.85
    static let minLaunchSpeed: CGFloat = 1550.0
    static let maxLaunchSpeed: CGFloat = 2900.0
    static let maxPullback: CGFloat = 26.0
    static let pierceGlideDuration: TimeInterval = 0.18
    static let deflectDuration: TimeInterval = 0.24
    static let returnDuration: TimeInterval = 0.36
    static let maxFlightDuration: TimeInterval = 2.5

    var phase: WoodenStickPhase = .idle
    var position: CGPoint = .zero
    var velocity: CGVector = .zero
    var angle: CGFloat = restAngle
    var angularVelocity: CGFloat = 0
    var charge: CGFloat = 0
    var isArmed: Bool = false
    var didNotifyArmed: Bool = false
    var lockedTargetID: String?
    var lockedTargetPoint: CGPoint?
    var opacity: CGFloat = 1.0
    var pressStartCursor: CGPoint = .zero
    var currentCursor: CGPoint = .zero
    var hasManualAim: Bool = false
    var trailPoints: [CGPoint] = []
    var flightElapsed: TimeInterval = 0

    var isCharging: Bool {
        if case .charging = phase { return true }
        return false
    }

    var isAnimating: Bool {
        phase != .idle
    }

    var tipPosition: CGPoint {
        CGPoint(
            x: position.x + cos(angle) * (Self.length * 0.55),
            y: position.y + sin(angle) * (Self.length * 0.55)
        )
    }

    var buttPosition: CGPoint {
        CGPoint(
            x: position.x - cos(angle) * (Self.length * 0.45),
            y: position.y - sin(angle) * (Self.length * 0.45)
        )
    }

    static func restPosition(in bounds: CGRect) -> CGPoint {
        CGPoint(x: bounds.minX + 64.0, y: bounds.maxY - 56.0)
    }

    mutating func syncIdlePose(bounds: CGRect) {
        guard phase == .idle else { return }
        position = Self.restPosition(in: bounds)
        velocity = .zero
        angle = Self.restAngle
        angularVelocity = 0
        charge = 0
        isArmed = false
        didNotifyArmed = false
        lockedTargetID = nil
        lockedTargetPoint = nil
        opacity = 1.0
        hasManualAim = false
        trailPoints.removeAll(keepingCapacity: true)
        flightElapsed = 0
    }

    func contains(screenPoint: CGPoint, in bounds: CGRect) -> Bool {
        switch phase {
        case .idle, .charging:
            let center = phase == .idle ? Self.restPosition(in: bounds) : position
            let currentAngle = phase == .idle ? Self.restAngle : angle
            let a = CGPoint(
                x: center.x - cos(currentAngle) * (Self.length * 0.45),
                y: center.y - sin(currentAngle) * (Self.length * 0.45)
            )
            let b = CGPoint(
                x: center.x + cos(currentAngle) * (Self.length * 0.55),
                y: center.y + sin(currentAngle) * (Self.length * 0.55)
            )
            let dist = Self.pointToSegmentDistance(point: screenPoint, a: a, b: b)
            return dist <= Self.shaftRadius + Self.hitPadding
        case .flying, .piercing, .deflecting, .returning:
            return false
        }
    }

    mutating func beginHold(at cursor: CGPoint, time: TimeInterval, bounds: CGRect, bodies: [BubbleBody]) {
        let restPos = Self.restPosition(in: bounds)
        phase = .charging(startTime: time)
        position = restPos
        velocity = .zero
        angularVelocity = 0
        charge = 0
        isArmed = false
        didNotifyArmed = false
        opacity = 1.0
        pressStartCursor = cursor
        currentCursor = cursor
        hasManualAim = false
        trailPoints.removeAll(keepingCapacity: true)
        flightElapsed = 0
        updateAim(restPos: restPos, bodies: bodies)
    }

    mutating func updateHold(cursor: CGPoint, time: TimeInterval, bounds: CGRect, bodies: [BubbleBody]) {
        guard case .charging = phase else { return }
        currentCursor = cursor
        if !hasManualAim && hypot(cursor.x - pressStartCursor.x, cursor.y - pressStartCursor.y) >= 8.0 {
            hasManualAim = true
        }
        updateAim(restPos: Self.restPosition(in: bounds), bodies: bodies)
    }

    @discardableResult
    mutating func endHold(time: TimeInterval, bounds: CGRect, bodies: [BubbleBody]) -> Bool {
        guard case .charging(let startTime) = phase else { return false }
        let held = max(0, time - startTime)
        let armThreshold = hasManualAim ? Self.manualAimArmDuration : Self.armHoldDuration
        let restPos = Self.restPosition(in: bounds)
        updateAim(restPos: restPos, bodies: bodies)

        let effectiveCharge = min(max(CGFloat(held / Self.fullChargeDuration), 0), 1)
        let armedNow = isArmed || held >= armThreshold

        guard armedNow else {
            phase = .idle
            syncIdlePose(bounds: bounds)
            return false
        }

        charge = effectiveCharge
        let speed = Self.minLaunchSpeed + (Self.maxLaunchSpeed - Self.minLaunchSpeed) * charge
        velocity = CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed)
        angularVelocity = 0
        phase = .flying
        isArmed = true
        opacity = 1.0
        trailPoints = [buttPosition]
        flightElapsed = 0
        return true
    }

    mutating func step(
        dt rawDt: TimeInterval,
        now: TimeInterval,
        bounds: CGRect,
        bodies: [BubbleBody],
        pierceableIDs: Set<String>
    ) -> StickStepEvent {
        let dt = min(max(rawDt, 0), 1.0 / 20.0)
        let restPos = Self.restPosition(in: bounds)

        switch phase {
        case .idle:
            syncIdlePose(bounds: bounds)
            return .none

        case .charging(let startTime):
            let held = max(0, now - startTime)
            let armThreshold = hasManualAim ? Self.manualAimArmDuration : Self.armHoldDuration
            charge = min(max(CGFloat(held / Self.fullChargeDuration), 0), 1)
            isArmed = held >= armThreshold

            updateAim(restPos: restPos, bodies: bodies)

            // Ease-out pullback recoil along negative aim direction
            let eased = 1.0 - pow(1.0 - charge, 2.0)
            let pullback = eased * Self.maxPullback
            position = CGPoint(
                x: restPos.x - cos(angle) * pullback,
                y: restPos.y - sin(angle) * pullback
            )
            opacity = 1.0

            if isArmed && !didNotifyArmed {
                didNotifyArmed = true
                return .armed
            }
            return .none

        case .flying:
            flightElapsed += dt
            let prevTip = tipPosition
            let dtCG = CGFloat(dt)
            position.x += velocity.dx * dtCG
            position.y += velocity.dy * dtCG
            let newTip = tipPosition

            trailPoints.append(buttPosition)
            if trailPoints.count > 10 {
                trailPoints.removeFirst(trailPoints.count - 10)
            }

            // Swept continuous tip intersection against every bubble body
            var earliestHit: (body: BubbleBody, t: CGFloat)?
            for body in bodies {
                if let t = Self.segmentCircleIntersection(
                    from: prevTip,
                    to: newTip,
                    center: body.position,
                    radius: body.radius
                ) {
                    if earliestHit == nil || t < earliestHit!.t {
                        earliestHit = (body, t)
                    }
                }
            }

            if let hit = earliestHit {
                let impactPoint = CGPoint(
                    x: prevTip.x + (newTip.x - prevTip.x) * hit.t,
                    y: prevTip.y + (newTip.y - prevTip.y) * hit.t
                )
                let tipOffsetX = cos(angle) * (Self.length * 0.55)
                let tipOffsetY = sin(angle) * (Self.length * 0.55)
                let spd = max(hypot(velocity.dx, velocity.dy), 1.0)
                let dir = CGVector(dx: velocity.dx / spd, dy: velocity.dy / spd)

                if pierceableIDs.contains(hit.body.id) {
                    position = CGPoint(
                        x: impactPoint.x - tipOffsetX + cos(angle) * 14.0,
                        y: impactPoint.y - tipOffsetY + sin(angle) * 14.0
                    )
                    velocity = CGVector(dx: velocity.dx * 0.28, dy: velocity.dy * 0.28)
                    angularVelocity = 0
                    phase = .piercing(entryID: hit.body.id, elapsed: 0)
                    return .pierced(entryID: hit.body.id, impactPoint: impactPoint, impactDirection: dir)
                } else {
                    let nxRaw = impactPoint.x - hit.body.position.x
                    let nyRaw = impactPoint.y - hit.body.position.y
                    let nLen = hypot(nxRaw, nyRaw)
                    let n = nLen > 1e-4 ? CGVector(dx: nxRaw / nLen, dy: nyRaw / nLen) : CGVector(dx: -dir.dx, dy: -dir.dy)
                    let vn = velocity.dx * n.dx + velocity.dy * n.dy
                    let rx = velocity.dx - 2.0 * vn * n.dx
                    let ry = velocity.dy - 2.0 * vn * n.dy
                    velocity = CGVector(dx: rx * 0.32, dy: ry * 0.32)
                    position = CGPoint(
                        x: impactPoint.x - tipOffsetX + n.dx * 6.0,
                        y: impactPoint.y - tipOffsetY + n.dy * 6.0
                    )
                    let cross = dir.dx * n.dy - dir.dy * n.dx
                    angularVelocity = (cross >= 0 ? 1.0 : -1.0) * 9.5
                    trailPoints.removeAll(keepingCapacity: true)
                    phase = .deflecting(entryID: hit.body.id, elapsed: 0)
                    return .deflected(entryID: hit.body.id, impactPoint: impactPoint, impactDirection: dir)
                }
            }

            let escapeBounds = bounds.insetBy(dx: -90, dy: -90)
            if !escapeBounds.contains(position) || flightElapsed >= Self.maxFlightDuration {
                phase = .returning(elapsed: 0)
                trailPoints.removeAll(keepingCapacity: true)
            }
            return .none

        case .piercing(let entryID, let elapsed):
            let nextElapsed = elapsed + dt
            let dtCG = CGFloat(dt)
            let drag = exp(-12.0 * dtCG)
            velocity.dx *= drag
            velocity.dy *= drag
            position.x += velocity.dx * dtCG
            position.y += velocity.dy * dtCG
            trailPoints.removeAll(keepingCapacity: true)

            if nextElapsed >= Self.pierceGlideDuration {
                phase = .returning(elapsed: 0)
            } else {
                phase = .piercing(entryID: entryID, elapsed: nextElapsed)
            }
            return .none

        case .deflecting(let entryID, let elapsed):
            let nextElapsed = elapsed + dt
            let dtCG = CGFloat(dt)
            let drag = exp(-8.0 * dtCG)
            velocity.dx *= drag
            velocity.dy *= drag
            position.x += velocity.dx * dtCG
            position.y += velocity.dy * dtCG
            angle += angularVelocity * dtCG
            angularVelocity *= drag
            trailPoints.removeAll(keepingCapacity: true)

            if nextElapsed >= Self.deflectDuration {
                angularVelocity = 0
                phase = .returning(elapsed: 0)
            } else {
                phase = .deflecting(entryID: entryID, elapsed: nextElapsed)
            }
            return .none

        case .returning(let elapsed):
            let nextElapsed = elapsed + dt
            if nextElapsed >= Self.returnDuration {
                phase = .idle
                syncIdlePose(bounds: bounds)
                return .none
            }

            phase = .returning(elapsed: nextElapsed)
            angularVelocity = 0
            let fadeOutDur = 0.14
            if nextElapsed < fadeOutDur {
                let p = CGFloat(nextElapsed / fadeOutDur)
                opacity = max(0, 1.0 - p)
            } else {
                let p = CGFloat((nextElapsed - fadeOutDur) / (Self.returnDuration - fadeOutDur))
                let eased = 1.0 - pow(1.0 - min(max(p, 0), 1), 3.0)
                let startPos = CGPoint(x: restPos.x - 38.0, y: restPos.y + 38.0)
                position = CGPoint(
                    x: startPos.x + (restPos.x - startPos.x) * eased,
                    y: startPos.y + (restPos.y - startPos.y) * eased
                )
                angle = Self.restAngle
                opacity = eased
            }
            return .none
        }
    }

    private mutating func updateAim(restPos: CGPoint, bodies: [BubbleBody]) {
        _ = bodies
        lockedTargetID = nil
        lockedTargetPoint = nil

        guard hasManualAim else {
            angle = Self.restAngle
            return
        }

        let aimDx = currentCursor.x - restPos.x
        let aimDy = currentCursor.y - restPos.y
        angle = hypot(aimDx, aimDy) > 4.0 ? atan2(aimDy, aimDx) : Self.restAngle
    }

    static func pointToSegmentDistance(point: CGPoint, a: CGPoint, b: CGPoint) -> CGFloat {
        let vx = b.x - a.x
        let vy = b.y - a.y
        let wx = point.x - a.x
        let wy = point.y - a.y
        let lenSq = vx * vx + vy * vy
        guard lenSq > 1e-6 else { return hypot(wx, wy) }
        let t = min(max((wx * vx + wy * vy) / lenSq, 0), 1)
        let projX = a.x + t * vx
        let projY = a.y + t * vy
        return hypot(point.x - projX, point.y - projY)
    }

    /// Continuous swept segment-circle intersection returning earliest `t` in `0...1`, or `nil`.
    static func segmentCircleIntersection(
        from p0: CGPoint,
        to p1: CGPoint,
        center: CGPoint,
        radius: CGFloat
    ) -> CGFloat? {
        let fx = p0.x - center.x
        let fy = p0.y - center.y
        let rSq = radius * radius
        if fx * fx + fy * fy <= rSq {
            return 0.0
        }

        let dx = p1.x - p0.x
        let dy = p1.y - p0.y
        let a = dx * dx + dy * dy
        guard a > 1e-8 else { return nil }

        let b = 2.0 * (fx * dx + fy * dy)
        let c = (fx * fx + fy * fy) - rSq
        let disc = b * b - 4.0 * a * c
        guard disc >= 0 else { return nil }

        let sqrtDisc = sqrt(disc)
        let t1 = (-b - sqrtDisc) / (2.0 * a)
        let t2 = (-b + sqrtDisc) / (2.0 * a)
        if t1 >= 0 && t1 <= 1 { return t1 }
        if t2 >= 0 && t2 <= 1 { return t2 }
        return nil
    }
}

// MARK: - Bubble Pop Burst Effect

struct BubblePopDroplet: Equatable {
    var position: CGPoint
    var velocity: CGVector
    var radius: CGFloat
    var initialRadius: CGFloat
}

struct BubblePopBurst: Equatable {
    let id: UUID
    let center: CGPoint
    let radius: CGFloat
    let colorHex: String
    let impactDirection: CGVector
    var elapsed: TimeInterval = 0
    let duration: TimeInterval = 0.38
    var droplets: [BubblePopDroplet]

    var progress: CGFloat {
        CGFloat(min(max(elapsed / duration, 0), 1))
    }

    var isFinished: Bool {
        elapsed >= duration
    }

    init(
        id: UUID = UUID(),
        center: CGPoint,
        radius: CGFloat,
        colorHex: String,
        impactDirection: CGVector,
        seed: Int
    ) {
        self.id = id
        self.center = center
        self.radius = radius
        self.colorHex = colorHex
        self.impactDirection = impactDirection

        var state = UInt64(bitPattern: Int64(seed)) ^ 0x9E37_79B9_7F4A_7C15
        func nextUnit() -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let val = Double((state >> 32) & 0xFFFF_FFFF) / Double(UInt32.max)
            return CGFloat(val)
        }

        let count = 22
        var generated: [BubblePopDroplet] = []
        generated.reserveCapacity(count)
        for idx in 0..<count {
            let baseAngle = (CGFloat(idx) / CGFloat(count)) * (2.0 * .pi) + (nextUnit() - 0.5) * 0.28
            let radial = CGVector(dx: cos(baseAngle), dy: sin(baseAngle))
            let startPos = CGPoint(
                x: center.x + radial.dx * radius * (0.78 + nextUnit() * 0.22),
                y: center.y + radial.dy * radius * (0.78 + nextUnit() * 0.22)
            )
            let radialSpeed = 160.0 + nextUnit() * 290.0
            let momentumBoost = 110.0 + nextUnit() * 140.0
            let vel = CGVector(
                dx: radial.dx * radialSpeed + impactDirection.dx * momentumBoost,
                dy: radial.dy * radialSpeed + impactDirection.dy * momentumBoost
            )
            let dropR = 1.6 + nextUnit() * 3.4
            generated.append(
                BubblePopDroplet(
                    position: startPos,
                    velocity: vel,
                    radius: dropR,
                    initialRadius: dropR
                )
            )
        }
        self.droplets = generated
    }

    mutating func step(dt rawDt: TimeInterval) {
        let dt = min(max(rawDt, 0), 1.0 / 20.0)
        elapsed += dt
        let dtCG = CGFloat(dt)
        let drag = exp(-3.4 * dtCG)
        let p = progress

        for idx in droplets.indices {
            droplets[idx].velocity.dy -= 420.0 * dtCG
            droplets[idx].velocity.dx *= drag
            droplets[idx].velocity.dy *= drag
            droplets[idx].position.x += droplets[idx].velocity.dx * dtCG
            droplets[idx].position.y += droplets[idx].velocity.dy * dtCG
            droplets[idx].radius = droplets[idx].initialRadius * max(0.15, 1.0 - p * 0.85)
        }
    }
}
