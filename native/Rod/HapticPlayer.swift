import Foundation
import CoreHaptics
import BassCastCore

/// Plays the line on the Taptic Engine: one looping continuous player whose intensity and sharpness are driven
/// from HapticMapping (pulses included), plus one-shot patterns for bite, hookset, break-off and landing.
final class HapticPlayer {
    private var engine: CHHapticEngine?
    private var continuous: CHHapticAdvancedPatternPlayer?
    private(set) var available = false
    private let baseSharpness: Float = 0.5

    func start() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { available = false; return }
        do {
            let e = try CHHapticEngine()
            e.isAutoShutdownEnabled = false
            e.playsHapticsOnly = true
            e.resetHandler = { [weak self] in try? self?.restart() }
            e.stoppedHandler = { [weak self] _ in try? self?.restart() }
            engine = e
            try restart()
            available = true
        } catch {
            available = false
        }
    }

    private func restart() throws {
        guard let e = engine else { return }
        try e.start()
        let ev = CHHapticEvent(eventType: .hapticContinuous,
                               parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                                            CHHapticEventParameter(parameterID: .hapticSharpness, value: baseSharpness)],
                               relativeTime: 0, duration: 30)
        let p = try e.makeAdvancedPlayer(with: CHHapticPattern(events: [ev], parameters: []))
        p.loopEnabled = true
        try p.start(atTime: CHHapticTimeImmediate)
        try p.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0, relativeTime: 0)], atTime: CHHapticTimeImmediate)
        continuous = p
    }

    /// Call at display rate. level is HapticMapping.modulated(...) for this instant.
    func setContinuous(level: Double, sharpness: Double) {
        guard available, let p = continuous else { return }
        try? p.sendParameters([
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: Float(clamp(level, 0, 1)), relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: Float(clamp(sharpness, 0, 1)) - baseSharpness, relativeTime: 0),
        ], atTime: CHHapticTimeImmediate)
    }

    func play(_ event: HapticEvent) {
        guard available, let e = engine, event != .none else { return }
        let events: [CHHapticEvent] = HapticMapping.pattern(for: event).map { b in
            let params = [CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(b.intensity)),
                          CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(b.sharpness))]
            return b.duration > 0
                ? CHHapticEvent(eventType: .hapticContinuous, parameters: params, relativeTime: b.time, duration: b.duration)
                : CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: b.time)
        }
        if let pattern = try? CHHapticPattern(events: events, parameters: []), let player = try? e.makePlayer(with: pattern) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }
}
