import Foundation

public struct HapticParams: Equatable {
    public var intensity: Double
    public var sharpness: Double
    public var pulseHz: Double
    public init(intensity: Double, sharpness: Double, pulseHz: Double) {
        self.intensity = intensity; self.sharpness = sharpness; self.pulseHz = pulseHz
    }
    public static let off = HapticParams(intensity: 0, sharpness: 0, pulseHz: 0)
}

/// One transient or short continuous event in a pattern (Core Haptics friendly, platform free).
public struct HapticBeat: Equatable {
    public var time: Double, intensity: Double, sharpness: Double, duration: Double   // duration 0 = transient
}

/// Tension -> Taptic Engine mapping. Pure and unit-tested; the iPhone app plays exactly these numbers.
public enum HapticMapping {
    /// Continuous feel of the line. tension and drag in newtons.
    /// Intensity and sharpness rise with tension / line strength. Pulses speed up as the load climbs toward the drag setting.
    public static func continuous(tensionN: Double, lineStrengthN: Double, dragN: Double) -> HapticParams {
        let t = clamp(tensionN / max(lineStrengthN, 1e-6), 0, 1.2)
        if t < 0.02 { return .off }
        let load = clamp(tensionN / max(dragN, 1), 0, 1)
        let intensity = clamp(0.18 + 0.82 * pow(min(t, 1), 0.7), 0, 1)
        let sharpness = clamp(0.25 + 0.6 * min(t, 1), 0, 1)
        let pulse = 2 + 16 * pow(load, 1.5)
        return HapticParams(intensity: intensity, sharpness: sharpness, pulseHz: pulse)
    }

    /// Lure working on a retrieve: a light tick that follows crank speed.
    public static func retrieve(crank: Double) -> HapticParams {
        guard crank > 0.05 else { return .off }
        return HapticParams(intensity: 0.12, sharpness: 0.7, pulseHz: clamp(4 * crank, 2, 10))
    }

    /// Instantaneous output intensity at time t: pulses dip the level so the beat is felt, deeper at low tension.
    public static func modulated(_ p: HapticParams, time: Double) -> Double {
        guard p.intensity > 0 else { return 0 }
        guard p.pulseHz > 0 else { return p.intensity }
        let phase = (time * p.pulseHz).truncatingRemainder(dividingBy: 1)
        let on = phase < 0.5 ? 1.0 : 0.0
        let depth = 0.55
        return p.intensity * (1 - depth + depth * on)
    }

    public static func pattern(for event: HapticEvent) -> [HapticBeat] {
        switch event {
        case .none: return []
        case .bite: return [HapticBeat(time: 0, intensity: 0.55, sharpness: 0.85, duration: 0),
                            HapticBeat(time: 0.09, intensity: 0.35, sharpness: 0.8, duration: 0)]
        case .hookset: return [HapticBeat(time: 0, intensity: 1.0, sharpness: 1.0, duration: 0),
                               HapticBeat(time: 0.0, intensity: 1.0, sharpness: 0.9, duration: 0.12)]
        case .breakoff: return [HapticBeat(time: 0, intensity: 1.0, sharpness: 1.0, duration: 0),
                                HapticBeat(time: 0.07, intensity: 0.7, sharpness: 0.6, duration: 0),
                                HapticBeat(time: 0.16, intensity: 0.45, sharpness: 0.3, duration: 0),
                                HapticBeat(time: 0.26, intensity: 0.25, sharpness: 0.1, duration: 0.35)]
        case .landed: return [HapticBeat(time: 0, intensity: 0.5, sharpness: 0.4, duration: 0),
                              HapticBeat(time: 0.15, intensity: 0.7, sharpness: 0.5, duration: 0),
                              HapticBeat(time: 0.3, intensity: 0.9, sharpness: 0.6, duration: 0)]
        case .splash: return [HapticBeat(time: 0, intensity: 0.3, sharpness: 0.3, duration: 0)]
        case .shakeoff: return [HapticBeat(time: 0, intensity: 0.6, sharpness: 0.5, duration: 0),
                                HapticBeat(time: 0.12, intensity: 0.6, sharpness: 0.5, duration: 0)]
        }
    }

    /// Strongest single beat in an event pattern.
    public static func peak(of event: HapticEvent) -> Double { pattern(for: event).map(\.intensity).max() ?? 0 }
}
