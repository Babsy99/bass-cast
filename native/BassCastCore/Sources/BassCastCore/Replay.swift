import Foundation

/// One 100 Hz frame of the gyro-to-haptic pipeline, after the packets have been through the real wire format.
public struct PipelineFrame {
    public var t: Double
    public var phase: GamePhase
    public var plan: SyntheticAngler.Plan
    public var motion: MotionPacket       // decoded on the "Mac" side
    public var haptic: HapticCommand      // decoded on the "phone" side
    public var tensionN: Double
    public var dragN: Double
    public var stamina: Double
    public var rodBend: Double
    public var outputIntensity: Double    // what the Taptic Engine level is at this instant (pulse-modulated)
    public var events: [GameEvent]
}

/// Runs a simulated phone through: MotionPacket.encode -> decode -> GameSession.step -> HapticCommand.encode -> decode
/// -> HapticMapping.modulated. Exactly the code the apps run, minus the radio.
public func runPipelineReplay(seed: UInt64 = 7, plans: [SyntheticAngler.Plan] = [.land, .breakOff], maxSeconds: Double = 240,
                              hz: Double = 100) throws -> [PipelineFrame] {
    let session = GameSession(config: GameConfig(seed: seed))
    var angler = SyntheticAngler(plans: plans)
    let dt = 1 / hz
    var frames: [PipelineFrame] = []
    var seq: UInt32 = 0
    var t = 0.0
    while t < maxSeconds {
        t += dt
        let ns = UInt64((t * 1e9).rounded())
        let wireOut = angler.nextPacket(session: session, dt: dt, clockNs: ns).encode()
        let motion = try MotionPacket(decoding: wireOut)
        let ev = session.step(dt: dt, input: RodInput(packet: motion))
        seq &+= 1
        let hc = try HapticCommand(decoding: session.hapticCommand(seq: seq, sentNs: ns, echoPhoneNs: motion.sentNs, holdNs: 0).encode())
        let params = HapticParams(intensity: Double(hc.intensity), sharpness: Double(hc.sharpness), pulseHz: Double(hc.pulseHz))
        var out = HapticMapping.modulated(params, time: t)
        if hc.event != .none { out = max(out, HapticMapping.peak(of: hc.event)) }
        frames.append(PipelineFrame(t: t, phase: session.phase, plan: angler.currentPlan, motion: motion, haptic: hc,
                                    tensionN: session.tension, dragN: session.phase == .fight ? session.dragN : 0, stamina: session.stamina,
                                    rodBend: session.rodBend, outputIntensity: out, events: ev))
        if angler.finished { break }
    }
    return frames
}

public func eventName(_ e: GameEvent) -> String {
    switch e {
    case .castStarted: return "bail"
    case .cast(let c): return String(format: "cast %.0fm", c.distance)
    case .splash: return "splash"
    case .noticed: return "bass follows"
    case .strike: return "BITE"
    case .hookset: return "HOOKSET"
    case .missed: return "missed"
    case .refused: return "refused"
    case .landed(_, let w): return String(format: "LANDED %.2f lb", w)
    case .brokeOff: return "BREAK-OFF"
    case .shookOff: return "shook off"
    case .lureRetrieved: return "lure in"
    }
}
