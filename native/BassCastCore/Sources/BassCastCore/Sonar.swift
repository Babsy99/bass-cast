import Foundation

/// One vertical slice of the (simulated) fish finder, newest on the right. Depths in metres.
public struct SonarColumn: Equatable {
    public var bottom: Double
    public var returns: [SonarReturn]
    public var lureDepth: Double?
}

public struct SonarReturn: Equatable { public var depth: Double; public var strength: Double }

/// Lowrance-style 2D sonar SIMULATED from game state: bottom under the boat, and fish inside a wide cone
/// drawn at their slant range, so a fish passing through the cone paints an arch.
public enum SonarSim {
    public static let coneRadius = 18.0   // generous on purpose: this is a simulated, wide-cone finder

    public static func column(session s: GameSession) -> SonarColumn {
        let bottom = s.map.depth(x: s.boatPos.x, z: s.boatPos.z)
        var returns: [SonarReturn] = []
        for f in s.fish where f.state != .gone {
            let h = f.pos.flatDistance(to: s.boatPos)
            guard h < coneRadius else { continue }
            let d = -f.pos.y
            let apparent = d + h * h * 0.004   // a fish at the cone edge reads a little deeper: that is what paints the arch
            guard bottom - 0.5 > 0.5 else { continue }
            returns.append(SonarReturn(depth: min(apparent, bottom - 0.5), strength: clamp(1 - h / coneRadius, 0.15, 1) * clamp(f.weightLb / 4, 0.4, 1)))
        }
        let lureDepth: Double? = s.lureInWater && s.lure.flatDistance(to: s.boatPos) < coneRadius ? s.lureDepth : nil
        return SonarColumn(bottom: bottom, returns: returns, lureDepth: lureDepth)
    }
}
