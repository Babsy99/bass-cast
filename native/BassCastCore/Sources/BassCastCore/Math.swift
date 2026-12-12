import Foundation

@inline(__always) public func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

/// Small 3D vector so the core builds on Linux without simd. x = east, y = up, z = south (SceneKit style).
public struct V3: Equatable, Codable {
    public var x: Double, y: Double, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    public static let zero = V3(0, 0, 0)
    public static func + (a: V3, b: V3) -> V3 { V3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: V3, b: V3) -> V3 { V3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: V3, s: Double) -> V3 { V3(a.x * s, a.y * s, a.z * s) }
    public var length: Double { (x * x + y * y + z * z).squareRoot() }
    public var flatLength: Double { (x * x + z * z).squareRoot() }
    public var normalized: V3 { let l = length; return l > 1e-9 ? self * (1 / l) : .zero }
    public func flatDistance(to o: V3) -> Double { (self - o).flatLength }
}

/// Heading convention: 0 = north (-z), positive = clockwise (towards +x / east).
@inline(__always) public func headingVector(_ heading: Double) -> V3 { V3(sin(heading), 0, -cos(heading)) }

@inline(__always) public func wrapAngle(_ a: Double) -> Double {
    var r = a.truncatingRemainder(dividingBy: 2 * .pi)
    if r > .pi { r -= 2 * .pi }
    if r < -.pi { r += 2 * .pi }
    return r
}
