import Foundation

/// One rod sample as the game sees it (decoded from a MotionPacket, or from the Mac keyboard fallback).
public struct RodInput: Equatable {
    public var pitch: Double = 0.5      // radians, + = tip up
    public var yaw: Double = 0          // radians, arbitrary zero
    public var pitchRate: Double = 0    // rad/s, + = tip moving up
    public var crank: Double = 0        // reel handle rev/s
    public var drag: Double = 0.5       // knob 0...1
    public var bail = false
    public var simulated = false
    public init() {}
    public init(packet p: MotionPacket) {
        pitch = Double(p.pitch); yaw = Double(p.yaw); pitchRate = Double(p.pitchRate)
        crank = Double(p.crank); drag = Double(p.drag); bail = p.buttons.contains(.bail)
        simulated = p.buttons.contains(.simulated)
    }
}

public struct CastResult: Equatable {
    public var distance: Double     // metres
    public var aimOffset: Double    // radians relative to where the rod pointed when the bail was pressed
    public var peakRate: Double     // rad/s, forward (tip-down) flick speed
}

public struct CastTuning {
    public var minDistance = 4.0
    public var maxDistance = 42.0
    public var minFlickRate = 2.5    // rad/s: below this it is a lob
    public var maxFlickRate = 14.0   // rad/s: a hard flick, saturates
    public var flickWindow = 0.35    // s: how far back before release we look for the flick peak
    public var backSwingPitch = 0.9  // rad (~52 deg): rod must come back at least this far
    public init() {}
}

/// Distance from the flick's peak forward angular velocity. Pure, unit-tested.
public func castDistance(peakRate: Double, tuning: CastTuning = CastTuning()) -> Double {
    if peakRate < tuning.minFlickRate { return tuning.minDistance * 0.5 }
    let t = clamp((peakRate - tuning.minFlickRate) / (tuning.maxFlickRate - tuning.minFlickRate), 0, 1)
    return tuning.minDistance + (tuning.maxDistance - tuning.minDistance) * pow(t, 0.85)
}

/// Hold bail -> swing back -> flick forward -> release bail. Feed every sample; returns a cast on release.
public struct CastDetector {
    public enum Stage: Equatable { case idle, armed, backSwing, flicking }
    public private(set) var stage: Stage = .idle
    public var tuning = CastTuning()
    private var armYaw = 0.0
    private var recent: [(t: Double, rate: Double)] = []
    private var maxBack = 0.0

    public init(tuning: CastTuning = CastTuning()) { self.tuning = tuning }

    public mutating func reset() { stage = .idle; recent.removeAll(); maxBack = 0 }

    public mutating func feed(t: Double, input: RodInput) -> CastResult? {
        switch stage {
        case .idle:
            if input.bail { stage = .armed; armYaw = input.yaw; recent.removeAll(); maxBack = input.pitch }
            return nil
        default:
            break
        }
        maxBack = max(maxBack, input.pitch)
        recent.append((t, -input.pitchRate))   // forward flick = tip moving down = negative pitch rate
        recent.removeAll { t - $0.t > tuning.flickWindow }
        if stage == .armed, maxBack >= tuning.backSwingPitch { stage = .backSwing }
        if stage == .backSwing, -input.pitchRate > tuning.minFlickRate { stage = .flicking }
        if !input.bail {
            let peak = recent.map(\.rate).max() ?? 0
            let swungBack = stage == .backSwing || stage == .flicking
            let result = CastResult(distance: castDistance(peakRate: swungBack ? peak : 0, tuning: tuning),
                                    aimOffset: wrapAngle(input.yaw - armYaw), peakRate: peak)
            reset()
            return result
        }
        return nil
    }
}
