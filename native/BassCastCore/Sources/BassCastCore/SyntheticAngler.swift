import Foundation

/// A scripted "player" that produces phone motion the way a person would: swing back and flick to cast,
/// swipe to crank, jerk up on a bite, pump and reel in the fight. It only looks at what a player can see
/// (the lake structure and the game's on-screen state). Used for the CI proof run and the gyro-to-haptic video.
/// Everything it produces is SIMULATED input, flagged as such in every packet.
public struct SyntheticAngler {
    public enum Plan: Equatable { case land, breakOff }
    public var plans: [Plan]
    public private(set) var planIndex = 0
    public private(set) var pitch = 0.45
    public private(set) var yaw = 0.0
    private var lastPitch = 0.45
    private var lastYaw = 0.0
    private var phaseClock = 0.0
    private var lastPhase: GamePhase = .ready
    private var castTarget: StructureKind = .weedBed
    private var castPlan: (aim: Double, flickRate: Double)?
    private var armYaw = 0.0
    private var crank = 0.0
    private var drag = 0.5
    private var bail = false
    private var seq: UInt32 = 0
    private var noise: SeededRNG

    public init(plans: [Plan] = [.land, .breakOff], seed: UInt64 = 99) { self.plans = plans; noise = SeededRNG(seed: seed) }

    public var currentPlan: Plan { plans[min(planIndex, plans.count - 1)] }
    public var finished: Bool { planIndex >= plans.count }

    /// Next motion packet for this frame, built from what the game shows.
    public mutating func nextPacket(session s: GameSession, dt: Double, clockNs: UInt64) -> MotionPacket {
        if s.phase != lastPhase {
            if (lastPhase == .landed || lastPhase == .lost), s.phase == .ready { planIndex += 1 }
            lastPhase = s.phase; phaseClock = 0
        } else { phaseClock += dt }
        let plan = currentPlan
        let tc = phaseClock
        switch s.phase {
        case .ready:
            crank = 0; drag = plan == .land ? 0.5 : 0.5
            if castPlan == nil {
                let target = s.map.structure(plan == .land ? .weedBed : .timber)
                castTarget = target.kind
                let v = target.center - s.boatPos
                let dist = v.flatLength - 1
                let bearing = atan2(v.x, -v.z)
                // invert castDistance() to pick a flick speed, like a player who has learned the rod
                let tu = s.config.cast
                let u = pow(clamp((dist - tu.minDistance) / (tu.maxDistance - tu.minDistance), 0, 1), 1 / 0.85)
                castPlan = (wrapAngle(bearing - s.boatHeading), tu.minFlickRate + u * (tu.maxFlickRate - tu.minFlickRate))
            }
            pitch = approach(pitch, 0.45, dt * 2)
            if tc > 0.8 && !finished { bail = true; armYaw = yaw }   // press and hold the bail
        case .windup:
            guard let cp = castPlan else { break }
            bail = true
            if tc < 0.55 {                          // swing back over the shoulder, turning toward the target
                pitch = approach(pitch, 1.45, dt * 2.6)
                yaw = approach(yaw, armYaw + cp.aim, dt * 2.0)
            } else if pitch > 0.25 {                // forward flick at the planned speed
                pitch -= cp.flickRate * dt
            } else {
                bail = false                        // let go of the bail at the bottom of the flick
            }
        case .lureFlight:
            bail = false; castPlan = nil
            pitch = approach(pitch, 0.4, dt * 1.5)
        case .retrieve:
            // steady swipe-crank with little twitches of the rod tip
            crank = 1.15 + 0.15 * sin(tc * 2.3)
            pitch = 0.4 + 0.05 * sin(tc * 5.1) + 0.01 * noise.gaussian()
            drag = plan == .land ? 0.5 : 0.5
        case .bite:
            crank = 0
            if tc > 0.32 && tc < 0.5 { pitch += 7.0 * dt }  // the jerk: ~7 rad/s tip-up
        case .fight:
            if plan == .land {
                drag = 0.5
                let load = s.tension / max(s.fight?.dragN ?? 1, 1)
                crank = load < 0.55 ? 1.7 : (load < 0.85 ? 0.6 : 0)
                pitch = approach(pitch, 0.95 + 0.12 * sin(tc * 1.4), dt * 1.5)   // rod high, slow pumps
            } else {
                drag = approach(drag, 1.0, dt * 1.2)   // cranks the drag down tight...
                crank = 3.0                            // ...and horses it with the rod pointed at the fish
                pitch = approach(pitch, 0.08, dt * 2)
            }
        case .landed, .lost:
            crank = 0
            pitch = approach(pitch, 0.6, dt)
        }
        var p = MotionPacket()
        seq &+= 1
        p.seq = seq; p.sentNs = clockNs
        p.pitch = Float(pitch); p.yaw = Float(yaw)
        p.pitchRate = Float((pitch - lastPitch) / max(dt, 1e-6))
        p.yawRate = Float((yaw - lastYaw) / max(dt, 1e-6))
        p.crank = Float(crank); p.drag = Float(drag)
        p.buttons = bail ? [.bail, .simulated] : [.simulated]
        lastPitch = pitch; lastYaw = yaw
        return p
    }
}

@inline(__always) func approach(_ v: Double, _ target: Double, _ step: Double) -> Double {
    v < target ? min(target, v + step) : max(target, v - step)
}
