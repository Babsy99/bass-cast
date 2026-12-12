import Foundation

public enum StructureKind: String, Codable, CaseIterable { case weedBed, dock, dropOff, timber }

public struct LakeStructure: Equatable {
    public var kind: StructureKind
    public var center: V3      // y = 0 at the surface
    public var radius: Double
}

/// The one lake in this cut. A made-up place; all numbers are metres. Boat starts at the origin facing north (-z).
public struct LakeMap {
    public var name = "Lantern Hollow Lake (fictional)"
    public var minX = -42.0, maxX = 42.0, minZ = -62.0, maxZ = 18.0
    public var clarity = 1.0   // 1 = average stained water; scales how far bass notice a lure
    public var structures: [LakeStructure] = [
        LakeStructure(kind: .weedBed, center: V3(-16, 0, -22), radius: 7),
        LakeStructure(kind: .dock, center: V3(24, 0, -18), radius: 5),
        LakeStructure(kind: .dropOff, center: V3(0, 0, -11), radius: 4),
        LakeStructure(kind: .timber, center: V3(9, 0, -34), radius: 5),
    ]
    public init() {}

    public func structure(_ k: StructureKind) -> LakeStructure { structures.first { $0.kind == k }! }

    /// Bottom depth (positive metres) at a point: a 3 m shelf by the boat that drops to 8.5 m past z = -14,
    /// shallow weedy flat to the west, and it shoals up to the shore.
    public func depth(x: Double, z: Double) -> Double {
        let s = smoothstep(-8, -15, z)
        var d = 3.0 + (8.5 - 3.0) * s
        let westFlat = smoothstep(-6, -14, x)
        d = d + (2.4 - d) * westFlat * 0.85
        let edge = min(x - minX, maxX - x, z - minZ, maxZ - z)
        d *= clamp(edge / 12, 0.05, 1)
        return max(d, 0.3)
    }

    public func contains(_ p: V3, margin: Double = 0) -> Bool {
        p.x > minX + margin && p.x < maxX - margin && p.z > minZ + margin && p.z < maxZ - margin
    }

    public func clampInside(_ p: V3, margin: Double) -> V3 {
        V3(clamp(p.x, minX + margin, maxX - margin), p.y, clamp(p.z, minZ + margin, maxZ - margin))
    }
}

@inline(__always) public func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    let t = clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
}
