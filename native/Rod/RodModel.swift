import Foundation
import CoreMotion
import QuartzCore
import SwiftUI
import BassCastCore

/// The iPhone as rod and reel: Core Motion at 100 Hz in, haptic commands from the Mac out to the Taptic Engine.
final class RodModel: ObservableObject {
    @Published var status = "Starting..."
    @Published var paired = false
    @Published var phase: GamePhase = .ready
    @Published var tension = 0.0
    @Published var pitchDeg = 0.0
    @Published var crank = 0.0
    @Published var drag = 0.5
    @Published var bailHeld = false
    @Published var latencyText = "-"
    @Published var lastEvent = ""
    @Published var hapticsAvailable = false
    @Published var motionAvailable = false
    @Published var manualHost = ""
    let previewMode: Bool

    private let motion = CMMotionManager()
    private let motionQueue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; q.qualityOfService = .userInteractive; return q }()
    private let link = RodLinkClient()
    private let haptics = HapticPlayer()
    private let lock = NSLock()
    private var seq: UInt32 = 0
    private var lastHapticSent: UInt64 = 0
    private var lastHapticRecv: UInt64 = 0
    private var hapticParams = HapticParams.off
    private var lastEventPlayed: (HapticEvent, UInt64) = (.none, 0)
    private var stats = LatencyStats()
    private var crankValue = 0.0
    private var dragValue = 0.5
    private var bail = false
    private var lastSwipe: (CGPoint, CFTimeInterval)?
    private var display: CADisplayLink?
    private var uiClock = 0.0

    init() {
        previewMode = ProcessInfo.processInfo.arguments.contains("-preview")
    }

    func start() {
        haptics.start()
        hapticsAvailable = haptics.available
        motionAvailable = motion.isDeviceMotionAvailable
        if previewMode || !motion.isDeviceMotionAvailable {
            status = previewMode ? "SIMULATOR PREVIEW: no motion sensors, values are placeholders" : "No motion sensors on this device"
            if previewMode { phase = .fight; tension = 0.62; pitchDeg = 48; crank = 1.3; drag = 0.55; latencyText = "-"; lastEvent = "preview" }
        }
        link.onStatus = { [weak self] s in DispatchQueue.main.async { self?.status = s; self?.paired = self?.link.connected ?? false } }
        link.onHaptic = { [weak self] h, now in self?.received(h, now) }
        link.browse()
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 100
            motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: motionQueue) { [weak self] dm, _ in
                guard let self, let dm else { return }
                self.sendMotion(dm)
            }
        }
        let d = CADisplayLink(target: self, selector: #selector(frame(_:)))
        d.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        d.add(to: .main, forMode: .common)
        display = d
    }

    /// Rod pitch from gravity: 0 = level, +90 deg = straight up, > 90 deg = back over the shoulder (portrait, top of the phone = rod tip).
    static func rodPitch(gravity g: CMAcceleration) -> Double { atan2(-g.y, -g.z) }

    private func sendMotion(_ dm: CMDeviceMotion) {
        var p = MotionPacket()
        let now = monoNs()
        lock.lock()
        seq &+= 1
        p.seq = seq
        p.echoMacNs = lastHapticSent
        p.holdNs = lastHapticSent > 0 ? UInt32(clamping: now &- lastHapticRecv) : 0
        p.crank = Float(crankValue)
        p.drag = Float(dragValue)
        p.buttons = bail ? [.bail] : []
        lock.unlock()
        p.pitch = Float(Self.rodPitch(gravity: dm.gravity))
        p.roll = Float(dm.attitude.roll)
        p.yaw = Float(-dm.attitude.yaw)          // game yaw is clockwise-positive
        p.pitchRate = Float(dm.rotationRate.x)   // + = top of the phone (rod tip) moving up
        p.yawRate = Float(-dm.rotationRate.z)
        p.rollRate = Float(dm.rotationRate.y)
        p.sentNs = monoNs()
        link.send(p)
        let deg = Double(p.pitch) * 180 / .pi
        DispatchQueue.main.async { self.pitchDeg = deg }
    }

    private func received(_ h: HapticCommand, _ now: UInt64) {
        lock.lock()
        lastHapticSent = h.sentNs; lastHapticRecv = now
        if let ms = oneWayLatencyMs(nowNs: now, echoedSentNs: h.echoPhoneNs, remoteHoldNs: h.holdNs) { stats.add(ms) }
        hapticParams = HapticParams(intensity: Double(h.intensity), sharpness: Double(h.sharpness), pulseHz: Double(h.pulseHz))
        var play: HapticEvent = .none
        if h.event != .none, !(lastEventPlayed.0 == h.event && now &- lastEventPlayed.1 < 300_000_000) {
            play = h.event; lastEventPlayed = (h.event, now)
        }
        lock.unlock()
        if play != .none { haptics.play(play) }
        let ph = GamePhase(rawValue: h.phase) ?? .ready
        let tn = Double(h.tension)
        DispatchQueue.main.async {
            self.phase = ph; self.tension = tn
            if play != .none { self.lastEvent = "\(play)" }
        }
    }

    @objc private func frame(_ d: CADisplayLink) {
        lock.lock()
        let p = hapticParams
        // crank decays when the thumb stops swiping
        if let s = lastSwipe, d.timestamp - s.1 > 0.12 { crankValue = max(0, crankValue - 8 * (d.targetTimestamp - d.timestamp)) }
        let c = crankValue
        let summary = stats.summary
        lock.unlock()
        haptics.setContinuous(level: HapticMapping.modulated(p, time: d.timestamp), sharpness: p.sharpness)
        uiClock += d.targetTimestamp - d.timestamp
        if uiClock > 0.1 {
            uiClock = 0
            if !previewMode { crank = c }
            if let m = summary.medianMs, let p95 = summary.p95Ms { latencyText = String(format: "median %.1f ms · p95 %.1f ms", m, p95) }
            paired = link.connected
        }
    }

    // MARK: controls

    func setBail(_ down: Bool) { lock.lock(); bail = down; lock.unlock(); bailHeld = down }

    func setDrag(_ v: Double) { lock.lock(); dragValue = v; lock.unlock(); drag = v }

    /// Swipe pad: thumb speed sets crank speed (about 420 points of swipe = one handle turn).
    func swipe(at point: CGPoint) {
        let now = CACurrentMediaTime()
        lock.lock()
        if let last = lastSwipe, now - last.1 < 0.2, now > last.1 {
            let dist = hypot(point.x - last.0.x, point.y - last.0.y)
            let revPerSec = Double(dist) / 420 / (now - last.1)
            crankValue = crankValue * 0.6 + clamp(revPerSec, 0, 4) * 0.4
        }
        lastSwipe = (point, now)
        lock.unlock()
    }

    func endSwipe() { lock.lock(); lastSwipe = (lastSwipe?.0 ?? .zero, CACurrentMediaTime() - 1); lock.unlock() }

    func connectManual() {
        let host = manualHost.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { return }
        link.connect(host: host)
    }
}
