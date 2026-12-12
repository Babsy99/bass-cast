import Foundation
import BassCastCore

/// Mac keyboard fallback for the rod, so the loop can be played without an iPhone.
/// Space: hold = bail + swing back, release = flick (longer hold, harder flick). Left/Right: aim. Up/Down: rod tip.
/// R: crank, E: crank fast, J: jerk to set the hook, [ and ]: drag.
struct KeyboardRod {
    var space = false, up = false, down = false, left = false, right = false, crank = false, crankFast = false
    var dragKnob = 0.5
    private(set) var pitch = 0.45
    private(set) var yaw = 0.0
    private var holdTime = 0.0
    private var flickLeft = 0.0
    private var flickRate = 0.0
    private var jerkLeft = 0.0

    mutating func pressSpace() { if !space && flickLeft <= 0 { space = true; holdTime = 0 } }
    mutating func releaseSpace() {
        guard space else { return }
        space = false
        flickRate = clamp(3 + holdTime * 9, 3, 14)
        flickLeft = 0.16
    }
    mutating func jerk() { jerkLeft = 0.12 }

    /// When the phone is driving, keep the keyboard rod where the phone left it so a hand-over is smooth.
    mutating func sync(from r: RodInput) { pitch = r.pitch; yaw = r.yaw; dragKnob = r.drag }

    mutating func step(dt: Double) -> RodInput {
        var r = RodInput()
        var rate = 0.0
        if flickLeft > 0 {
            rate = -flickRate
            flickLeft -= dt
            r.bail = flickLeft > 0
            if flickLeft <= 0 { pitch = 0.4 }
        } else if space {
            holdTime += dt
            r.bail = true
            if pitch < 1.5 { rate = 2.6 }
        } else {
            if up { rate = 1.0 }
            if down { rate = -1.0 }
        }
        if jerkLeft > 0 { rate = 7; jerkLeft -= dt }
        pitch = clamp(pitch + rate * dt, -0.2, 1.6)
        yaw += ((right ? 1 : 0) - (left ? 1 : 0)) * 0.8 * dt
        r.pitch = pitch; r.pitchRate = rate; r.yaw = yaw
        r.crank = crankFast ? 2.4 : (crank ? 1.2 : 0)
        r.drag = dragKnob
        return r
    }
}
