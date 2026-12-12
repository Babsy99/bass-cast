import Foundation

public struct FightTuning {
    public var lineStrengthN = 53.4        // 12 lb test monofilament
    public var maxDragN = 62.0             // drag knob at 1.0 (above line strength, so a locked drag can break off)
    public var spoolMetresPerRev = 0.72    // line recovered per reel-handle turn
    public var rodLength = 2.1
    public var rodPowerN = 34.0            // tension that gives a full rod bend
    public var breakHoldTime = 0.25        // s above line strength before it parts
    public var slackTensionN = 1.0
    public var slackTime = 2.0             // s of slack line before the bass throws the hook
    public var landDistance = 2.5          // m from the rod tip
    public var landStamina = 0.3
    public init() {}
}

public enum FightOutcome: Equatable { case none, landed, brokeOff, shookOff }

/// Deterministic line-tension fight. Fish distance vs line out gives stretch; stretch times stiffness gives tension;
/// the drag slips when tension exceeds its setting; the rod angle cushions the line.
public struct FightModel {
    public var tuning: FightTuning
    public let weightLb: Double
    public private(set) var fishDist: Double
    public private(set) var lineOut: Double
    public private(set) var tension = 0.0
    public private(set) var stamina = 1.0
    public private(set) var dragN = 0.0
    public private(set) var slipping = false
    public private(set) var rodBend = 0.0
    public private(set) var outcome: FightOutcome = .none
    public private(set) var bearing: Double
    public private(set) var surge = 1.0
    public private(set) var fishPullN = 0.0
    private var surgeTimer: Double
    private var surgeLeft = 0.0
    private var overload = 0.0
    private var slack = 0.0
    private var lateral = 0.0
    public private(set) var elapsed = 0.0

    public init(weightLb: Double, distance: Double, bearing: Double, tuning: FightTuning = FightTuning(), rng: inout SeededRNG) {
        self.weightLb = weightLb; self.tuning = tuning; self.bearing = bearing
        fishDist = distance; lineOut = distance - 0.15   // hookset leaves the line just taut
        surgeTimer = rng.range(0.4, 1.2)                  // first run comes right after the hookset
    }

    /// Line stiffness in N/m: longer line stretches more; a high rod soaks up more.
    public func stiffness(rodPitch: Double) -> Double {
        let rodAngle = clamp(rodPitch / 1.2, 0, 1)
        let cushion = 1.0 - 0.6 * rodAngle
        return 900.0 / max(lineOut, 3.0) * cushion
    }

    public mutating func step(dt: Double, rodPitch: Double, pitchRate: Double, crank: Double, dragKnob: Double, rng: inout SeededRNG) {
        guard outcome == .none else { return }
        elapsed += dt
        dragN = clamp(dragKnob, 0, 1) * tuning.maxDragN

        // Fish: runs (surges) at random, weaker as stamina drops.
        surgeTimer -= dt
        if surgeLeft > 0 { surgeLeft -= dt; if surgeLeft <= 0 { surge = 1 } }
        else if surgeTimer <= 0 {
            surge = rng.range(1.8, 2.6); surgeLeft = rng.range(1.0, 2.5); surgeTimer = rng.range(2.0, 5.0)
            lateral = rng.range(-0.35, 0.35)
        }
        if fishDist < tuning.landDistance + 1, stamina > tuning.landStamina + 0.1, surgeLeft <= 0 {
            surge = 2.2; surgeLeft = 1.2   // boat-side run
        }
        fishPullN = (4 + 3.0 * weightLb) * (0.3 + 0.7 * stamina) * surge
        let mobility = 0.08
        let vFish = clamp((fishPullN - tension) * mobility, -1.2, 2.5)
        fishDist = max(0.5, fishDist + vFish * dt)
        bearing += lateral * dt * (surgeLeft > 0 ? 1 : 0.3)

        // Angler: reel crank takes line in; lifting the rod tip pulls too (pumping).
        let crankIn = max(crank, 0) * tuning.spoolMetresPerRev
        let pump = clamp(pitchRate, -3, 3) * tuning.rodLength * 0.5
        lineOut = max(0.6, lineOut - crankIn * dt - pump * dt)

        let k = stiffness(rodPitch: rodPitch)
        var t = k * max(0, fishDist - lineOut)
        slipping = false
        if t > dragN {
            lineOut = fishDist - dragN / k   // spool pays line out at the drag setting
            t = dragN; slipping = true
        }
        if lineOut > fishDist { lineOut = fishDist }   // slack line can't be longer than the distance in this model
        tension = t
        rodBend = clamp(t / tuning.rodPowerN, 0, 1)

        // Stamina: drains under load, recovers a little on slack.
        stamina -= (t / (8 + 6 * weightLb)) * 0.05 * dt + (surgeLeft > 0 ? 0.004 * dt : 0)
        if t < 3 { stamina += 0.01 * dt }
        stamina = clamp(stamina, 0, 1)

        // Outcomes.
        if t >= tuning.lineStrengthN { overload += dt } else { overload = max(0, overload - dt * 2) }
        if overload >= tuning.breakHoldTime { outcome = .brokeOff; tension = 0; rodBend = 0; return }
        if t < tuning.slackTensionN { slack += dt } else { slack = 0 }
        if slack >= tuning.slackTime { outcome = .shookOff; return }
        if fishDist <= tuning.landDistance, stamina <= tuning.landStamina { outcome = .landed }
    }
}
