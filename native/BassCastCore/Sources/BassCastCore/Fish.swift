import Foundation

public enum FishState: Equatable { case holding, following, striking, refused, hooked, gone }

/// Largemouth bass. Simple species-plausible rules: holds tight to cover, sits shallower at dawn and dusk,
/// notices a lure inside a radius, follows it, then strikes or turns away depending on how natural it moves.
public struct Bass: Equatable {
    public var id: Int
    public var home: V3            // surface point of the cover it relates to
    public var homeKind: StructureKind
    public var pos: V3             // y is negative depth
    public var weightLb: Double
    public var aggression: Double  // 0...1
    public var state: FishState = .holding
    public var cooldown = 0.0
    public var followTime = 0.0
    public var wanderPhase: Double

    public var lengthIn: Double { 10.5 * pow(weightLb, 1.0 / 3.0) + 1.5 }   // rough largemouth length-weight
}

public enum BassBehavior {
    /// Preferred depth (m) for largemouth by hour of day: shallow at dawn/dusk, deeper midday.
    public static func preferredDepth(hour: Double) -> Double {
        let h = hour.truncatingRemainder(dividingBy: 24)
        switch h {
        case 5..<9: return 2.2
        case 9..<16: return 5.5
        case 16..<20: return 2.6
        default: return 3.5
        }
    }

    /// How natural a retrieve speed (m/s) looks: 1 = in the sweet spot.
    public static func naturalness(lureSpeed v: Double) -> Double {
        if v < 0.12 { return 0.25 }
        if v < 0.3 { return 0.6 }
        if v <= 1.3 { return 1.0 }
        if v <= 1.9 { return 0.45 }
        return 0.1
    }

    public static func noticeRadius(clarity: Double) -> Double { 7.0 * clarity }

    public static func spawn(map: LakeMap, count: Int, rng: inout SeededRNG, hour: Double) -> [Bass] {
        var out: [Bass] = []
        let homes = map.structures
        for i in 0..<count {
            let s = homes[i % homes.count]
            let a = rng.range(0, 2 * .pi), r = rng.range(0, s.radius)
            let home = V3(s.center.x + cos(a) * r, 0, s.center.z + sin(a) * r)
            // Lognormal-ish weights, median ~2.4 lb, clamped to 0.9...7.5 lb.
            let w = clamp(exp(log(2.4) + 0.45 * rng.gaussian()), 0.9, 7.5)
            let depth = min(preferredDepth(hour: hour), map.depth(x: home.x, z: home.z) - 0.4)
            out.append(Bass(id: i, home: home, homeKind: s.kind, pos: V3(home.x, -max(depth, 0.5), home.z),
                            weightLb: (w * 100).rounded() / 100, aggression: rng.range(0.45, 0.95),
                            wanderPhase: rng.range(0, 2 * .pi)))
        }
        return out
    }
}
