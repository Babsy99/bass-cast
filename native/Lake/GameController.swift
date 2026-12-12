import SwiftUI
import AppKit
import SceneKit
import BassCastCore

struct LandedInfo: Equatable { var weight: Double; var lengthIn: Double }

struct HUDState {
    var phase: GamePhase = .ready
    var linkStatus = "Starting the link..."
    var rodSource = "Keyboard (no rod paired)"
    var rodPaired = false
    var rodSimulated = false
    var latency = LatencyStats().summary
    var phoneLatency: LatencySummary?
    var tensionN = 0.0
    var dragN = 31.0
    var lineStrengthN = 53.4
    var stamina = 1.0
    var rodBend = 0.0
    var crank = 0.0
    var rodPitch = 0.0
    var slipping = false
    var livewell: [Double] = []
    var landed: LandedInfo?
    var lossReason: String?
    var castDistance: Double?
    var flash: String?
    var sonar: [SonarColumn] = []
    var lureDepth: Double?
    var bottomDepth = 3.0
    var following = 0
    var hapticIntensity = 0.0
    var hapticPulseHz = 0.0
    var exportedPath: String?
    var proofNote: String?
}

final class GameController: ObservableObject {
    @Published var hud = HUDState()
    let session = GameSession(config: GameConfig(seed: 7))
    let scene: LakeScene
    let scnView: SCNView
    private(set) var proof: ProofRunner?
    var paused = false
    var keyboard = KeyboardRod()
    private var keys = Set<UInt16>()
    private let server = LakeLinkServer()
    private let lock = NSLock()
    private var latestPacket: MotionPacket?
    private var latestPacketAt: UInt64 = 0
    private var replyTemplate = HapticCommand()
    private var latchedEvent: HapticEvent = .none
    private var latchUntil: UInt64 = 0
    private var macLatency = LatencyStats()
    private var replySeq: UInt32 = 0
    private var peer = ""
    private var timer: Timer?
    private var lastTick = monoNs()
    private var sonarClock = 0.0
    private var hudClock = 0.0
    private var sonar: [SonarColumn] = []
    private var flash: (text: String, until: Double)?
    private var monitor: Any?

    init(proofDir: String?) {
        scene = LakeScene(session: session)
        let v = SCNView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
        v.scene = scene.scene
        v.pointOfView = scene.camera
        v.antialiasingMode = .multisampling4X
        v.rendersContinuously = true
        v.isPlaying = true
        v.backgroundColor = .black
        scnView = v
        server.onStatus = { [weak self] s in DispatchQueue.main.async { self?.hud.linkStatus = s } }
        server.onMotion = { [weak self] p, now, peer in self?.handleMotion(p, now, peer) }
        server.start(serviceName: "Bass Cast Lake", advertise: proofDir == nil)   // proof runs skip Bonjour so macOS shows no Local Network prompt over the screenshots
        if let dir = proofDir { proof = ProofRunner(dir: dir, controller: self) }
        installKeyMonitor()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: network (runs on the link queue)

    private func handleMotion(_ p: MotionPacket, _ now: UInt64, _ from: String) {
        lock.lock()
        latestPacket = p; latestPacketAt = now; peer = from
        if let ms = oneWayLatencyMs(nowNs: now, echoedSentNs: p.echoMacNs, remoteHoldNs: p.holdNs) { macLatency.add(ms) }
        replySeq &+= 1
        var c = replyTemplate
        c.seq = replySeq
        c.echoPhoneNs = p.sentNs
        c.event = now < latchUntil ? latchedEvent : .none
        let sent = monoNs()
        c.sentNs = sent
        c.holdNs = UInt32(clamping: sent &- now)
        let bytes = c.encode()
        lock.unlock()
        server.send(bytes)
    }

    // MARK: game loop (main thread)

    private func tick() {
        let now = monoNs()
        let dt = min(Double(now &- lastTick) / 1e9, 0.05)
        lastTick = now
        proof?.preTick(dt: dt)
        if paused { return }

        lock.lock()
        let pkt = latestPacket
        let fresh = pkt != nil && now &- latestPacketAt < 500_000_000
        lock.unlock()

        let input: RodInput
        if fresh, let pkt { input = RodInput(packet: pkt); keyboard.sync(from: input) }
        else { input = keyboard.step(dt: dt) }

        let boat = BoatControl(throttle: (keys.contains(13) ? 1 : 0) - (keys.contains(1) ? 1 : 0),
                               steer: (keys.contains(2) ? 1 : 0) - (keys.contains(0) ? 1 : 0))
        let events = session.step(dt: dt, input: input, boat: boat)
        for e in events {
            switch e {
            case .hookset: flash = ("HOOK SET!", session.t + 1.2)
            case .splash: flash = ("Splash", session.t + 0.8)
            case .brokeOff: flash = ("BREAK-OFF", session.t + 2.0)
            case .shookOff: flash = ("Shook off on slack line", session.t + 2.0)
            case .missed: flash = ("Missed the hookset: jerk up faster", session.t + 1.8)
            default: break
            }
        }
        scene.handle(events: events)
        scene.update(dt: dt)

        let c = session.hapticCommand(seq: 0, sentNs: 0, echoPhoneNs: 0, holdNs: 0)
        lock.lock()
        replyTemplate = c
        if session.lastEvent != .none { latchedEvent = session.lastEvent; latchUntil = now + 150_000_000 }
        lock.unlock()

        sonarClock += dt
        if sonarClock >= 1.0 / 12 {
            sonarClock = 0
            sonar.append(SonarSim.column(session: session))
            if sonar.count > 200 { sonar.removeFirst(sonar.count - 200) }
        }
        hudClock += dt
        if hudClock >= 1.0 / 30 { hudClock = 0; publishHUD(fresh: fresh, input: input) }
        proof?.postTick(events: events)
    }

    func publishHUD(fresh: Bool, input: RodInput) {
        var h = hud
        h.phase = session.phase
        h.rodPaired = fresh
        h.rodSimulated = fresh && input.simulated
        lock.lock()
        h.latency = macLatency.summary
        let peerName = peer
        lock.unlock()
        h.rodSource = fresh ? (input.simulated ? "Simulated rod over loopback UDP (CI proof run, not a phone)" : "iPhone rod: \(peerName)") : "Keyboard (no rod paired)"
        h.phoneLatency = proof?.phoneSideLatency
        h.tensionN = session.tension
        h.dragN = session.dragN
        h.lineStrengthN = session.config.fight.lineStrengthN
        h.stamina = session.stamina
        h.rodBend = session.rodBend
        h.crank = input.crank
        h.rodPitch = input.pitch
        h.slipping = session.fight?.slipping ?? false
        h.livewell = session.livewell
        h.landed = session.phase == .landed ? session.lastLanded.map { LandedInfo(weight: $0.weightLb, lengthIn: $0.lengthIn) } : nil
        h.lossReason = session.phase == .lost ? session.lastLoss?.rawValue : nil
        h.castDistance = session.lastCast?.distance
        if let f = flash, f.until > session.t { h.flash = f.text } else { h.flash = nil }
        h.sonar = sonar
        h.lureDepth = session.lureInWater ? session.lureDepth : nil
        h.bottomDepth = session.map.depth(x: session.boatPos.x, z: session.boatPos.z)
        h.following = session.fish.filter { $0.state == .following || $0.state == .striking }.count
        h.hapticIntensity = session.haptic.intensity
        h.hapticPulseHz = session.haptic.pulseHz
        h.proofNote = proof?.note
        hud = h
    }

    var latencySummary: LatencySummary { lock.lock(); defer { lock.unlock() }; return macLatency.summary }
    var latencySamples: [Double] { lock.lock(); defer { lock.unlock() }; return macLatency.samples }

    @discardableResult
    func exportLatency(to dir: URL? = nil) -> URL? {
        let f = ISO8601DateFormatter()
        let report = LatencyReport(generatedAt: f.string(from: Date()), link: hud.rodSource, macSide: latencySummary,
                                   phoneSide: proof?.phoneSideLatency, recentSamplesMs: Array(latencySamples.suffix(500)))
        let folder = dir ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("BassCast")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = f.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = folder.appendingPathComponent(dir == nil ? "latency-\(stamp).json" : "latency.json")
        do { try report.json().write(to: url); hud.exportedPath = url.path; return url } catch { hud.exportedPath = "Export failed: \(error)"; return nil }
    }

    // MARK: keyboard

    private func installKeyMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in
            guard let self, !e.modifierFlags.contains(.command) else { return e }
            self.handleKey(code: e.keyCode, down: e.type == .keyDown, isRepeat: e.type == .keyDown && e.isARepeat)
            return nil
        }
    }

    private func handleKey(code: UInt16, down: Bool, isRepeat: Bool) {
        if down { keys.insert(code) } else { keys.remove(code) }
        switch code {
        case 49: if down { keyboard.pressSpace() } else { keyboard.releaseSpace() }   // space
        case 123: keyboard.left = down
        case 124: keyboard.right = down
        case 126: keyboard.up = down
        case 125: keyboard.down = down
        case 15: keyboard.crank = down          // R
        case 14: keyboard.crankFast = down      // E
        case 38: if down && !isRepeat { keyboard.jerk() }   // J
        case 33: if down { keyboard.dragKnob = max(0, keyboard.dragKnob - 0.05) }   // [
        case 30: if down { keyboard.dragKnob = min(1, keyboard.dragKnob + 0.05) }   // ]
        case 37: if down && !isRepeat { exportLatency() }   // L
        default: break
        }
    }
}
