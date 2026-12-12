import Foundation
import AppKit
import BassCastCore

/// CI proof run (launch with --proof <dir>). Pairs a SIMULATED rod with the real Lake app over real UDP
/// (Bonjour first, 127.0.0.1 fallback), plays one cast-fight loop with the scripted angler, and pauses at each
/// click-path stage so the workflow can grab the screen with screencapture. Every packet is flagged simulated.
final class ProofRunner {
    static func proofDirFromArguments() -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--proof"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    let dir: URL
    weak var controller: GameController?
    private let client = RodLinkClient()
    private var angler = SyntheticAngler(plans: [.land])
    private let lock = NSLock()
    private var lastHapticSent: UInt64 = 0
    private var lastHapticRecv: UInt64 = 0
    private var rodLatency = LatencyStats()
    private var stage = 0
    private var waiting: String?
    private var waitStarted = Date()
    private var pairedClock: Double?
    private var clock = 0.0
    private var lastPacket = MotionPacket()
    private var finishedAt: Double?
    private var log: [String] = []
    private(set) var note: String? = "CI PROOF RUN: simulated rod, no phone"
    private let stages = ["01-lake-idle-paired", "02-cast-arc", "03-lure-sonar-fish", "04-bite-hookset", "05-fight", "06-landed"]

    init(dir: String, controller: GameController) {
        self.dir = URL(fileURLWithPath: dir)
        self.controller = controller
        try? FileManager.default.createDirectory(at: self.dir, withIntermediateDirectories: true)
        client.onHaptic = { [weak self] h, now in
            guard let self else { return }
            self.lock.lock()
            if let ms = oneWayLatencyMs(nowNs: now, echoedSentNs: h.echoPhoneNs, remoteHoldNs: h.holdNs) { self.rodLatency.add(ms) }
            self.lastHapticSent = h.sentNs; self.lastHapticRecv = now
            self.lock.unlock()
        }
        client.onStatus = { [weak self] s in self?.write("rod: \(s)") }
        client.browse()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, !self.client.connected else { return }
            self.write("Bonjour did not pair in 4 s, falling back to 127.0.0.1:\(lakeUDPPort)")
            self.client.connect(host: "127.0.0.1")
        }
        write("proof run started")
    }

    var phoneSideLatency: LatencySummary? { lock.lock(); defer { lock.unlock() }; return rodLatency.totalCount > 0 ? rodLatency.summary : nil }

    private func write(_ s: String) {
        let line = String(format: "[%7.2f] ", clock) + s
        log.append(line)
        try? log.joined(separator: "\n").write(to: dir.appendingPathComponent("proof-log.txt"), atomically: true, encoding: .utf8)
    }

    /// Runs before the game step: sends this frame's simulated rod packet over UDP.
    func preTick(dt: Double) {
        clock += dt
        guard let c = controller else { return }
        if let w = waiting {
            let done = FileManager.default.fileExists(atPath: dir.appendingPathComponent(w + ".done").path)
            if done || Date().timeIntervalSince(waitStarted) > 15 {
                write("\(w): \(done ? "captured by CI" : "no CI capture within 15 s, continuing")")
                waiting = nil; c.paused = false
            } else {
                sendPacket(lastPacket)   // keep the link alive while paused
                return
            }
        }
        guard client.connected else { return }
        lastPacket = angler.nextPacket(session: c.session, dt: dt, clockNs: monoNs())
        sendPacket(lastPacket)
    }

    private func sendPacket(_ p0: MotionPacket) {
        var p = p0
        let now = monoNs()
        lock.lock()
        p.sentNs = now
        p.echoMacNs = lastHapticSent
        p.holdNs = lastHapticSent > 0 ? UInt32(clamping: now &- lastHapticRecv) : 0
        lock.unlock()
        client.send(p)
    }

    func postTick(events: [GameEvent]) {
        guard let c = controller, waiting == nil else { return }
        let s = c.session
        if pairedClock == nil, c.hud.rodPaired { pairedClock = clock; write("paired, rod packets arriving") }
        guard let paired = pairedClock else { return }
        let recentFish = c.hud.sonar.suffix(36).contains { !$0.returns.isEmpty }
        var hit = false
        switch stage {
        case 0: hit = clock - paired > 0.5 && s.phase == .ready
        case 1: hit = s.phase == .lureFlight && s.phaseTime > (s.flight?.duration ?? 1) * 0.45
        case 2: hit = s.phase == .retrieve && ((recentFish && s.fish.contains { $0.state == .following }) || s.phaseTime > 2.2)
        case 3: hit = events.contains { if case .hookset = $0 { return true }; return false }
        case 4: hit = s.phase == .fight && (s.fight?.elapsed ?? 0) > 5 && s.tension > 0.45 * (s.fight?.dragN ?? 99)
        case 5: hit = s.phase == .landed && s.phaseTime > 0.4
        default:
            if finishedAt == nil {
                finishedAt = clock
                c.exportLatency(to: dir)
                write("latency exported; proof run complete")
                try? "done".write(to: dir.appendingPathComponent("complete"), atomically: true, encoding: .utf8)
            } else if clock - finishedAt! > 2 { NSApp.terminate(nil) }
            return
        }
        guard hit else { return }
        capture(stages[stage])
        stage += 1
    }

    private func capture(_ name: String) {
        guard let c = controller else { return }
        c.paused = true
        c.publishHUD(fresh: true, input: RodInput(packet: lastPacket))
        // Backup: the SceneKit frame on its own (no HUD), straight from the renderer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, let c = self.controller else { return }
            let img = c.scnView.snapshot()
            if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: self.dir.appendingPathComponent("scene-" + name + ".png"))
            }
            try? "ready".write(to: self.dir.appendingPathComponent(name + ".ready"), atomically: true, encoding: .utf8)
            self.write("\(name): paused, waiting for screencapture")
        }
        waiting = name
        waitStarted = Date().addingTimeInterval(0.4)
    }
}
