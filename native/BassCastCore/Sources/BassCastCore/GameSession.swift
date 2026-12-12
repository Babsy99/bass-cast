import Foundation

public enum GamePhase: UInt8, Equatable { case ready = 0, windup, lureFlight, retrieve, bite, fight, landed, lost

    public var label: String {
        switch self {
        case .ready: return "Ready: hold the bail, swing back, flick and let go"
        case .windup: return "Casting"
        case .lureFlight: return "Lure in the air"
        case .retrieve: return "Retrieve: swipe to crank"
        case .bite: return "BITE! Jerk the rod up to set the hook"
        case .fight: return "FISH ON"
        case .landed: return "Landed"
        case .lost: return "Lost it"
        }
    }
}

public enum LossReason: String, Equatable { case brokeOff = "Line broke", shookOff = "Shook off on slack line", missed = "Missed the hookset" }

public enum GameEvent: Equatable {
    case castStarted
    case cast(CastResult)
    case splash(V3)
    case noticed(Int)
    case strike(Int)
    case hookset(Int)
    case missed(Int)
    case refused(Int)
    case landed(Int, Double)
    case brokeOff(Int)
    case shookOff(Int)
    case lureRetrieved
}

public struct BoatControl: Equatable {
    public var throttle = 0.0   // trolling motor -1...1
    public var steer = 0.0      // -1 (left) ... 1 (right)
    public init(throttle: Double = 0, steer: Double = 0) { self.throttle = throttle; self.steer = steer }
}

public struct GameConfig {
    public var seed: UInt64 = 7
    public var hour = 7.0          // fixed morning in this cut
    public var fishCount = 8
    public var fight = FightTuning()
    public var cast = CastTuning()
    public var hooksetRate = 3.0   // rad/s upward jerk needed
    public var hooksetWindow = 1.4 // s after the bite
    public init(seed: UInt64 = 7) { self.seed = seed }
}

public struct LureFlight: Equatable {
    public var from: V3, to: V3, duration: Double, apex: Double
    public func position(at u: Double) -> V3 {
        let p = from + (to - from) * u
        return V3(p.x, p.y + 4 * apex * u * (1 - u), p.z)
    }
}

/// The whole cast-and-fight loop, platform free and deterministic for a given seed and input stream.
public final class GameSession {
    public let config: GameConfig
    public let map = LakeMap()
    public private(set) var rng: SeededRNG
    public private(set) var t = 0.0
    public private(set) var phase: GamePhase = .ready
    public private(set) var phaseTime = 0.0
    public private(set) var boatPos = V3(-8, 0, -9)   // start between the drop-off and the weed bed so the sonar sees fish
    public private(set) var boatHeading = 0.0
    public private(set) var boatSpeed = 0.0
    public private(set) var fish: [Bass]
    public private(set) var lure = V3.zero
    public private(set) var lureSpeed = 0.0
    public private(set) var flight: LureFlight?
    public private(set) var fight: FightModel?
    public private(set) var hookedFish: Int?
    public private(set) var livewell: [Double] = []
    public private(set) var lastCast: CastResult?
    public private(set) var lastLanded: Bass?
    public private(set) var lastLoss: LossReason?
    public private(set) var input = RodInput()
    public private(set) var haptic = HapticParams.off
    public private(set) var lastEvent: HapticEvent = .none
    public private(set) var eventLog: [(t: Double, event: GameEvent)] = []
    private var detector: CastDetector
    private var biteFish: Int?

    public init(config: GameConfig = GameConfig()) {
        self.config = config
        rng = SeededRNG(seed: config.seed)
        detector = CastDetector(tuning: config.cast)
        var r = rng
        fish = BassBehavior.spawn(map: map, count: config.fishCount, rng: &r, hour: config.hour)
        rng = r
        lure = rodTip
    }

    public var rodTip: V3 { boatPos + headingVector(boatHeading) * 1.6 + V3(0, 1.9, 0) }
    public var tension: Double { phase == .fight ? (fight?.tension ?? 0) : 0 }
    public var tensionNorm: Double { tension / config.fight.lineStrengthN }
    public var stamina: Double { phase == .fight ? (fight?.stamina ?? 1) : 1 }
    public var dragN: Double { let d = phase == .fight ? (fight?.dragN ?? 0) : 0; return d > 0 ? d : input.drag * config.fight.maxDragN }
    public var rodBend: Double { phase == .fight ? (fight?.rodBend ?? 0) : (phase == .retrieve ? clamp(input.crank * 0.05, 0, 0.12) : 0) }
    public var lureInWater: Bool { phase == .retrieve || phase == .bite || phase == .fight }
    public var livewellTotal: Double { livewell.reduce(0, +) }
    public var lureDepth: Double { max(0, -lure.y) }

    private func setPhase(_ p: GamePhase) { phase = p; phaseTime = 0 }

    @discardableResult
    public func step(dt: Double, input inp: RodInput, boat: BoatControl = BoatControl()) -> [GameEvent] {
        t += dt; phaseTime += dt; input = inp
        var events: [GameEvent] = []
        var event: HapticEvent = .none
        func emit(_ e: GameEvent, _ h: HapticEvent = .none) {
            events.append(e); eventLog.append((t, e))
            if h != .none, hapticPriority(h) > hapticPriority(event) { event = h }
        }

        // Boat: trolling motor with a little inertia. Only while the lure is not out.
        let canDrive = phase == .ready || phase == .landed || phase == .lost
        let targetSpeed = canDrive ? clamp(boat.throttle, -1, 1) * 1.2 : 0
        boatSpeed += (targetSpeed - boatSpeed) * min(1, dt * 1.5)
        if canDrive { boatHeading = wrapAngle(boatHeading + clamp(boat.steer, -1, 1) * 0.6 * dt * (0.4 + abs(boatSpeed))) }
        boatPos = map.clampInside(boatPos + headingVector(boatHeading) * (boatSpeed * dt), margin: 6)

        switch phase {
        case .ready:
            lure = rodTip
            if inp.bail { _ = detector.feed(t: t, input: inp); setPhase(.windup); emit(.castStarted) }
        case .windup:
            lure = rodTip
            if let c = detector.feed(t: t, input: inp) {
                lastCast = c
                let aim = boatHeading + c.aimOffset
                var to = boatPos + headingVector(aim) * c.distance
                to = map.clampInside(to, margin: 1.5); to.y = 0
                flight = LureFlight(from: rodTip, to: to, duration: 0.55 + c.distance / 45, apex: 2 + c.distance * 0.18)
                setPhase(.lureFlight); emit(.cast(c))
            }
        case .lureFlight:
            if let f = flight {
                let u = min(1, phaseTime / f.duration)
                lure = f.position(at: u)
                if u >= 1 { lure = f.to; setPhase(.retrieve); emit(.splash(f.to), .splash) }
            }
        case .retrieve, .bite:
            stepRetrieve(dt: dt, inp: inp, emit: emit)
        case .fight:
            stepFight(dt: dt, inp: inp, emit: emit)
        case .landed:
            if phaseTime > 3.5 { setPhase(.ready) }
        case .lost:
            if phaseTime > 2.5 { setPhase(.ready) }
        }

        if phase != .fight { stepFish(dt: dt, emit: emit) }

        // Continuous haptics follow the phase.
        switch phase {
        case .fight:
            haptic = HapticMapping.continuous(tensionN: tension, lineStrengthN: config.fight.lineStrengthN, dragN: dragN)
        case .retrieve: haptic = HapticMapping.retrieve(crank: inp.crank)
        default: haptic = .off
        }
        lastEvent = event
        return events
    }

    private func stepRetrieve(dt: Double, inp: RodInput, emit: (GameEvent, HapticEvent) -> Void) {
        let tip = rodTip
        var toTip = tip - lure; toTip.y = 0
        let dist = toTip.flatLength
        let speed = phase == .bite ? 0 : max(0, inp.crank) * config.fight.spoolMetresPerRev
        let move = min(dist, speed * dt)
        let old = lure
        lure = lure + toTip.normalized * move
        // Depth: a crankbait dives deeper with a low rod tip and faster crank, floats up when stopped.
        let bottom = map.depth(x: lure.x, z: lure.z)
        let targetDepth = speed > 0.05 ? clamp(0.8 + (0.6 - inp.pitch) * 1.5 + speed * 0.6, 0.3, min(2.8, bottom - 0.2)) : max(0.1, -lure.y - 0.3)
        lure.y += (-targetDepth - lure.y) * min(1, dt * 2)
        lureSpeed = (lure - old).length / max(dt, 1e-6)

        if phase == .bite, let id = biteFish {
            fish[id].pos = lure
            if inp.pitchRate >= config.hooksetRate {
                let bearing = atan2(lure.x - boatPos.x, -(lure.z - boatPos.z))
                var r = rng
                fight = FightModel(weightLb: fish[id].weightLb, distance: max(3, (lure - tip).flatLength), bearing: bearing, tuning: config.fight, rng: &r)
                rng = r
                fish[id].state = .hooked; hookedFish = id; biteFish = nil
                setPhase(.fight); emit(.hookset(id), .hookset)
            } else if phaseTime > config.hooksetWindow {
                fish[id].state = .refused; fish[id].cooldown = 15; biteFish = nil
                lastLoss = .missed
                setPhase(.retrieve); emit(.missed(id), .none)
            }
            return
        }
        if dist < 2.2 { lure = tip; setPhase(.ready); emit(.lureRetrieved, .none) }
    }

    private func stepFight(dt: Double, inp: RodInput, emit: (GameEvent, HapticEvent) -> Void) {
        guard var f = fight, let id = hookedFish else { return }
        var r = rng
        f.step(dt: dt, rodPitch: inp.pitch, pitchRate: inp.pitchRate, crank: inp.crank, dragKnob: inp.drag, rng: &r)
        rng = r
        fight = f
        let tip = rodTip
        let flat = headingVector(f.bearing) * f.fishDist
        var p = V3(tip.x, 0, tip.z) + flat
        p = map.clampInside(p, margin: 1)
        p.y = -clamp(0.4 + f.fishDist * 0.08, 0.4, 2.5)
        fish[id].pos = p; lure = p
        switch f.outcome {
        case .none: break
        case .landed:
            fish[id].state = .gone
            livewell.append(fish[id].weightLb); lastLanded = fish[id]
            hookedFish = nil
            setPhase(.landed); emit(.landed(id, fish[id].weightLb), .landed)
        case .brokeOff:
            fish[id].state = .refused; fish[id].cooldown = 30; fish[id].pos = p
            lastLoss = .brokeOff; hookedFish = nil
            setPhase(.lost); emit(.brokeOff(id), .breakoff)
        case .shookOff:
            fish[id].state = .refused; fish[id].cooldown = 30
            lastLoss = .shookOff; hookedFish = nil
            setPhase(.lost); emit(.shookOff(id), .shakeoff)
        }
    }

    private func stepFish(dt: Double, emit: (GameEvent, HapticEvent) -> Void) {
        let radius = BassBehavior.noticeRadius(clarity: map.clarity)
        let pref = BassBehavior.preferredDepth(hour: config.hour)
        for i in fish.indices {
            var b = fish[i]
            b.cooldown = max(0, b.cooldown - dt)
            b.wanderPhase += dt * 0.35
            switch b.state {
            case .holding:
                let d = min(pref, map.depth(x: b.home.x, z: b.home.z) - 0.4)
                let target = V3(b.home.x + cos(b.wanderPhase) * 2.2, -max(d, 0.5), b.home.z + sin(b.wanderPhase * 0.8) * 2.2)
                b.pos = b.pos + (target - b.pos) * min(1, dt * 0.6)
                if phase == .retrieve, b.cooldown <= 0, (lure - b.pos).length < radius, rng.chance(0.9 * dt) {
                    b.state = .following; b.followTime = 0; emit(.noticed(b.id), .none)
                }
            case .following:
                b.followTime += dt
                let behind = lure + (rodTip - lure).normalized * -0.8   // trails just behind the lure
                let dir = behind - b.pos
                let swim = min(dir.length, (1.0 + lureSpeed) * dt)
                b.pos = b.pos + dir.normalized * swim
                let nat = BassBehavior.naturalness(lureSpeed: lureSpeed)
                if phase != .retrieve || (lure - b.pos).length > radius * 1.6 {
                    b.state = .holding
                } else if b.followTime > 0.6, rng.chance(b.aggression * nat * 0.9 * dt) {
                    b.state = .striking; biteFish = b.id
                    fish[i] = b
                    setPhase(.bite); emit(.strike(b.id), .bite)
                    continue
                } else if rng.chance((0.08 + (1 - nat) * 0.5) * dt) {
                    b.state = .refused; b.cooldown = 10; emit(.refused(b.id), .none)
                }
            case .refused:
                let dir = V3(b.home.x, b.pos.y, b.home.z) - b.pos
                b.pos = b.pos + dir.normalized * min(dir.length, 1.2 * dt)
                if b.cooldown <= 0 { b.state = .holding }
            case .striking, .hooked, .gone:
                break
            }
            fish[i] = b
        }
    }

    /// Mac -> phone packet for this frame.
    public func hapticCommand(seq: UInt32, sentNs: UInt64, echoPhoneNs: UInt64, holdNs: UInt32) -> HapticCommand {
        var c = HapticCommand()
        c.seq = seq; c.sentNs = sentNs; c.echoPhoneNs = echoPhoneNs; c.holdNs = holdNs
        c.intensity = Float(haptic.intensity); c.sharpness = Float(haptic.sharpness); c.pulseHz = Float(haptic.pulseHz)
        c.tension = Float(tensionNorm); c.event = lastEvent; c.phase = phase.rawValue
        return c
    }
}

func hapticPriority(_ e: HapticEvent) -> Int {
    switch e {
    case .none: return 0
    case .splash: return 1
    case .shakeoff: return 2
    case .bite: return 3
    case .landed: return 4
    case .breakoff: return 5
    case .hookset: return 6
    }
}
