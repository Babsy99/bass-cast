import Foundation
import BassCastCore

// bc-replay [out.csv] [seed]
// Writes one CSV row per 100 Hz frame of the simulated gyro -> haptic pipeline (see runPipelineReplay).
let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "pipeline.csv"
let seed = args.count > 2 ? UInt64(args[2]) ?? 7 : 7
let frames = try runPipelineReplay(seed: seed)
var csv = "t,phase,plan,pitch,pitch_rate,yaw,crank,drag_knob,bail,tension_n,tension_norm,drag_n,stamina,rod_bend,hap_intensity,hap_sharpness,hap_pulse_hz,hap_event,hap_out,events\n"
for f in frames {
    let ev = f.events.map(eventName).joined(separator: "|")
    csv += String(format: "%.3f,%d,%@,%.4f,%.4f,%.4f,%.3f,%.3f,%d,%.3f,%.4f,%.2f,%.4f,%.4f,%.4f,%.4f,%.3f,%d,%.4f,",
                  f.t, Int(f.phase.rawValue), f.plan == .land ? "land" : "break", Double(f.motion.pitch), Double(f.motion.pitchRate), Double(f.motion.yaw),
                  Double(f.motion.crank), Double(f.motion.drag), f.motion.buttons.contains(.bail) ? 1 : 0, f.tensionN, f.tensionN / 53.4, f.dragN,
                  f.stamina, f.rodBend, Double(f.haptic.intensity), Double(f.haptic.sharpness), Double(f.haptic.pulseHz),
                  Int(f.haptic.event.rawValue), f.outputIntensity) + ev + "\n"
}
try csv.write(toFile: outPath, atomically: true, encoding: .utf8)
var summary: [String] = []
for f in frames { for e in f.events { summary.append(String(format: "%7.2fs  %@", f.t, eventName(e))) } }
print(summary.joined(separator: "\n"))
print("frames: \(frames.count), seconds: \(String(format: "%.2f", frames.last?.t ?? 0)), csv: \(outPath)")
