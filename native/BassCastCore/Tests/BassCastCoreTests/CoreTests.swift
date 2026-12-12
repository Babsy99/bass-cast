import XCTest
@testable import BassCastCore

final class ProtocolTests: XCTestCase {
    func testMotionRoundTrip() throws {
        var p = MotionPacket()
        p.seq = 123_456; p.sentNs = 987_654_321_012; p.echoMacNs = 55_555_555; p.holdNs = 4_200
        p.pitch = 0.75; p.roll = -0.1; p.yaw = 2.5; p.pitchRate = -9.25; p.yawRate = 0.5; p.rollRate = -0.25
        p.crank = 1.4; p.drag = 0.62; p.buttons = [.bail]
        let bytes = p.encode()
        XCTAssertEqual(bytes.count, MotionPacket.byteCount)
        XCTAssertEqual(wireKind(of: bytes), .motion)
        XCTAssertEqual(try MotionPacket(decoding: bytes), p)
    }

    func testHapticRoundTrip() throws {
        var h = HapticCommand()
        h.seq = 9; h.sentNs = 1; h.echoPhoneNs = 2; h.holdNs = 3
        h.intensity = 0.8; h.sharpness = 0.6; h.pulseHz = 12.5; h.tension = 0.9; h.event = .hookset; h.phase = GamePhase.fight.rawValue
        let bytes = h.encode()
        XCTAssertEqual(bytes.count, HapticCommand.byteCount)
        XCTAssertEqual(wireKind(of: bytes), .haptic)
        XCTAssertEqual(try HapticCommand(decoding: bytes), h)
    }

    func testRejectsGarbage() {
        XCTAssertThrowsError(try MotionPacket(decoding: [0xBC, 1]))
        XCTAssertThrowsError(try MotionPacket(decoding: [UInt8](repeating: 0, count: 80)))
        let h = HapticCommand().encode()
        XCTAssertThrowsError(try MotionPacket(decoding: h + [UInt8](repeating: 0, count: 40)))
    }

    func testOneWayLatencyFromEcho() {
        // sent at 1.000 s, echoed back at 1.030 s, remote held it 4 ms -> RTT 26 ms -> 13 ms one way
        XCTAssertEqual(oneWayLatencyMs(nowNs: 1_030_000_000, echoedSentNs: 1_000_000_000, remoteHoldNs: 4_000_000)!, 13, accuracy: 1e-9)
        XCTAssertNil(oneWayLatencyMs(nowNs: 5, echoedSentNs: 0, remoteHoldNs: 0))
    }
}

final class LatencyStatsTests: XCTestCase {
    func testMedianAndP95() {
        var s = LatencyStats(capacity: 1000)
        for i in 1...100 { s.add(Double(i)) }
        let sum = s.summary
        XCTAssertEqual(sum.count, 100)
        XCTAssertEqual(sum.medianMs!, 50.5, accuracy: 1e-9)
        XCTAssertEqual(sum.p95Ms!, 95, accuracy: 1e-9)
        XCTAssertEqual(sum.minMs, 1); XCTAssertEqual(sum.maxMs, 100)
        XCTAssertFalse(sum.meetsTarget)
    }

    func testRollingWindowAndTarget() {
        var s = LatencyStats(capacity: 10)
        for _ in 0..<50 { s.add(80) }
        for i in 0..<10 { s.add(5 + Double(i)) }   // window now holds only the fast samples
        XCTAssertEqual(s.summary.count, 10)
        XCTAssertEqual(s.summary.totalCount, 60)
        XCTAssertEqual(s.summary.p95Ms!, 14, accuracy: 1e-9)
        XCTAssertTrue(s.summary.meetsTarget)
        s.add(.nan); s.add(-1)
        XCTAssertEqual(s.summary.totalCount, 60)
    }

    func testReportJSON() throws {
        var s = LatencyStats(); [3.0, 4.0, 5.0].forEach { s.add($0) }
        let data = try LatencyReport(generatedAt: "2026-12-11T00:00:00Z", link: "test", macSide: s.summary, phoneSide: nil, recentSamplesMs: s.samples).json()
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual((obj["macSide"] as! [String: Any])["medianMs"] as! Double, 4)
    }
}

final class CastTests: XCTestCase {
    /// Known flick trace at 100 Hz: hold bail, swing back to 1.45 rad, flick forward at 9 rad/s, release.
    func flickTrace(rate: Double, yawTurn: Double) -> [(Double, RodInput)] {
        var out: [(Double, RodInput)] = []
        var t = 0.0, pitch = 0.4, yaw = 0.3
        func push(_ bail: Bool, _ rate: Double) {
            var r = RodInput(); r.pitch = pitch; r.yaw = yaw; r.pitchRate = rate; r.bail = bail
            out.append((t, r)); t += 0.01
        }
        push(false, 0)
        for _ in 0..<50 { pitch += 0.021; yaw += yawTurn / 50; push(true, 2.1) }   // back swing
        while pitch > 0.3 { pitch -= rate * 0.01; push(true, -rate) }             // flick
        push(false, -rate * 0.5)                                                   // release
        return out
    }

    func testCastDistanceFromKnownFlick() {
        var d = CastDetector()
        var result: CastResult?
        for (t, s) in flickTrace(rate: 9, yawTurn: 0.25) { if let r = d.feed(t: t, input: s) { result = r } }
        let r = try! XCTUnwrap(result)
        XCTAssertEqual(r.peakRate, 9, accuracy: 1e-9)
        XCTAssertEqual(r.distance, castDistance(peakRate: 9), accuracy: 1e-9)
        XCTAssertEqual(r.distance, 4 + 38 * pow(6.5 / 11.5, 0.85), accuracy: 1e-9)   // ~25.1 m
        XCTAssertEqual(r.aimOffset, 0.25 * 49 / 50, accuracy: 1e-6)   // yaw turned after the bail went down
    }

    func testHarderFlickGoesFartherAndSaturates() {
        XCTAssertLessThan(castDistance(peakRate: 5), castDistance(peakRate: 10))
        XCTAssertEqual(castDistance(peakRate: 14), 42, accuracy: 1e-9)
        XCTAssertEqual(castDistance(peakRate: 30), 42, accuracy: 1e-9)
        XCTAssertEqual(castDistance(peakRate: 1), 2, accuracy: 1e-9)   // a lob
    }

    func testReleaseWithoutBackSwingIsALob() {
        var d = CastDetector()
        var r = RodInput(); r.bail = true; r.pitch = 0.3
        XCTAssertNil(d.feed(t: 0, input: r))
        r.pitchRate = -12; XCTAssertNil(d.feed(t: 0.01, input: r))
        r.bail = false
        XCTAssertEqual(d.feed(t: 0.02, input: r)?.distance, 2)
    }
}

final class HapticMappingTests: XCTestCase {
    let strength = 53.4

    func testSlackLineIsSilent() {
        XCTAssertEqual(HapticMapping.continuous(tensionN: 0, lineStrengthN: strength, dragN: 30), .off)
        XCTAssertEqual(HapticMapping.continuous(tensionN: 0.5, lineStrengthN: strength, dragN: 30), .off)
    }

    func testIntensityAndSharpnessRiseWithTension() {
        var last = HapticParams.off
        for n in stride(from: 3.0, through: 53.0, by: 5) {
            let p = HapticMapping.continuous(tensionN: n, lineStrengthN: strength, dragN: 62)
            XCTAssertGreaterThan(p.intensity, last.intensity)
            XCTAssertGreaterThan(p.sharpness, last.sharpness)
            XCTAssertLessThanOrEqual(p.intensity, 1)
            last = p
        }
        XCTAssertEqual(HapticMapping.continuous(tensionN: strength, lineStrengthN: strength, dragN: 62).intensity, 1, accuracy: 1e-9)
    }

    func testPulsesSpeedUpAsDragClimbs() {
        let lo = HapticMapping.continuous(tensionN: 8, lineStrengthN: strength, dragN: 31)
        let mid = HapticMapping.continuous(tensionN: 20, lineStrengthN: strength, dragN: 31)
        let atDrag = HapticMapping.continuous(tensionN: 31, lineStrengthN: strength, dragN: 31)
        XCTAssertLessThan(lo.pulseHz, mid.pulseHz)
        XCTAssertLessThan(mid.pulseHz, atDrag.pulseHz)
        XCTAssertEqual(atDrag.pulseHz, 18, accuracy: 1e-9)
    }

    func testModulationAndEventPatterns() {
        let p = HapticParams(intensity: 0.8, sharpness: 0.5, pulseHz: 10)
        XCTAssertEqual(HapticMapping.modulated(p, time: 0.01), 0.8, accuracy: 1e-9)            // pulse on
        XCTAssertEqual(HapticMapping.modulated(p, time: 0.07), 0.8 * 0.45, accuracy: 1e-9)     // pulse off
        XCTAssertEqual(HapticMapping.peak(of: .hookset), 1)
        XCTAssertEqual(HapticMapping.pattern(for: .hookset).first?.sharpness, 1)              // sharp transient first
        XCTAssertGreaterThan(HapticMapping.peak(of: .hookset), HapticMapping.peak(of: .bite))
        XCTAssertGreaterThanOrEqual(HapticMapping.pattern(for: .breakoff).count, 3)            // distinct pattern
        XCTAssertNotEqual(HapticMapping.pattern(for: .breakoff), HapticMapping.pattern(for: .hookset))
    }
}

final class FightTests: XCTestCase {
    /// Good technique: rod high, drag at half, crank only while the load is under the drag.
    func testSeededFightLandsFish() {
        var rng = SeededRNG(seed: 42)
        var f = FightModel(weightLb: 3.2, distance: 22, bearing: 0, rng: &rng)
        var maxT = 0.0
        var t = 0.0
        while f.outcome == .none && t < 300 {
            let load = f.tension / max(f.dragN, 1)
            let crank = load < 0.55 ? 1.7 : (load < 0.85 ? 0.6 : 0)
            f.step(dt: 0.01, rodPitch: 0.95, pitchRate: 0, crank: crank, dragKnob: 0.5, rng: &rng)
            maxT = max(maxT, f.tension); t += 0.01
        }
        XCTAssertEqual(f.outcome, .landed, "after \(t) s")
        XCTAssertLessThan(t, 120)
        XCTAssertGreaterThan(maxT, 10)               // it was a real fight
        XCTAssertLessThan(maxT, 53.4)                // never near line strength
    }

    /// Locked drag, rod pointed at the fish, cranking flat out: the 12 lb line parts.
    func testSeededFightBreaksOff() {
        var rng = SeededRNG(seed: 42)
        var f = FightModel(weightLb: 3.2, distance: 22, bearing: 0, rng: &rng)
        var t = 0.0
        while f.outcome == .none && t < 60 {
            f.step(dt: 0.01, rodPitch: 0.05, pitchRate: 0, crank: 3, dragKnob: 1.0, rng: &rng)
            t += 0.01
        }
        XCTAssertEqual(f.outcome, .brokeOff)
        XCTAssertLessThan(t, 20)
    }

    func testSlackLineShakesOff() {
        var rng = SeededRNG(seed: 3)
        var f = FightModel(weightLb: 2, distance: 15, bearing: 0, rng: &rng)
        var t = 0.0
        // push the rod toward the fish (negative pumping) so line goes slack
        while f.outcome == .none && t < 30 { f.step(dt: 0.01, rodPitch: 0.5, pitchRate: -3, crank: 0, dragKnob: 0.0, rng: &rng); t += 0.01 }
        XCTAssertEqual(f.outcome, .shookOff)
    }

    func testDeterministicForSeed() {
        func run() -> (Double, Double) {
            var rng = SeededRNG(seed: 11)
            var f = FightModel(weightLb: 4, distance: 18, bearing: 0, rng: &rng)
            for _ in 0..<3000 { f.step(dt: 0.01, rodPitch: 0.8, pitchRate: 0, crank: 1, dragKnob: 0.5, rng: &rng) }
            return (f.tension, f.stamina)
        }
        XCTAssertEqual(run().0, run().0)
        XCTAssertEqual(run().1, run().1)
    }
}

final class FishAndLakeTests: XCTestCase {
    func testDepthPreferenceByTimeOfDay() {
        XCTAssertLessThan(BassBehavior.preferredDepth(hour: 7), BassBehavior.preferredDepth(hour: 13))
        XCTAssertLessThan(BassBehavior.preferredDepth(hour: 18), BassBehavior.preferredDepth(hour: 12))
    }

    func testSpawnIsSeededAndNearCover() {
        var a = SeededRNG(seed: 5), b = SeededRNG(seed: 5)
        let map = LakeMap()
        let f1 = BassBehavior.spawn(map: map, count: 8, rng: &a, hour: 7)
        let f2 = BassBehavior.spawn(map: map, count: 8, rng: &b, hour: 7)
        XCTAssertEqual(f1, f2)
        for f in f1 {
            let s = map.structure(f.homeKind)
            XCTAssertLessThanOrEqual(f.home.flatDistance(to: s.center), s.radius + 1e-9)
            XCTAssertLessThan(-f.pos.y, map.depth(x: f.home.x, z: f.home.z))
            XCTAssert((0.9...7.5).contains(f.weightLb))
        }
    }

    func testLakeHasDropOff() {
        let m = LakeMap()
        XCTAssertLessThan(m.depth(x: 0, z: -2), 3.5)
        XCTAssertGreaterThan(m.depth(x: 0, z: -20), 7.5)
    }
}

final class PipelineTests: XCTestCase {
    /// End to end through the wire format: cast, bite, hookset, fight, land; then a locked-drag break-off.
    func testReplayLandsThenBreaksOff() throws {
        let frames = try runPipelineReplay(seed: 7)
        let events = frames.flatMap { f in f.events.map { (f.t, $0) } }
        func first(_ match: (GameEvent) -> Bool) -> Double? { events.first { match($0.1) }?.0 }
        let landed = try XCTUnwrap(first { if case .landed = $0 { return true }; return false })
        let broke = try XCTUnwrap(first { if case .brokeOff = $0 { return true }; return false })
        let hook = try XCTUnwrap(first { if case .hookset = $0 { return true }; return false })
        XCTAssertLessThan(hook, landed)
        XCTAssertLessThan(landed, broke)
        // haptics: the hookset frame carries the hookset event, the break-off frame the break-off pattern
        XCTAssertEqual(frames.first { $0.events.contains { if case .hookset = $0 { return true }; return false } }?.haptic.event, .hookset)
        XCTAssertEqual(frames.first { $0.events.contains { if case .brokeOff = $0 { return true }; return false } }?.haptic.event, .breakoff)
        // in the fight, haptic intensity tracks tension
        let fight = frames.filter { $0.phase == .fight && $0.tensionN > 1 }
        XCTAssertGreaterThan(fight.count, 100)
        let hi = fight.max { $0.tensionN < $1.tensionN }!, lo = fight.min { $0.tensionN < $1.tensionN }!
        XCTAssertGreaterThan(hi.haptic.intensity, lo.haptic.intensity)
        XCTAssertTrue(frames.allSatisfy { $0.motion.buttons.contains(.simulated) })
    }

    func testReplayIsDeterministic() throws {
        let a = try runPipelineReplay(seed: 7).map { $0.tensionN }
        let b = try runPipelineReplay(seed: 7).map { $0.tensionN }
        XCTAssertEqual(a, b)
    }
}
