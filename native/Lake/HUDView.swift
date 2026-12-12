import SwiftUI
import BassCastCore

private let panelBG = Color.black.opacity(0.62)

struct HUDView: View {
    let hud: HUDState
    let onExport: () -> Void

    var body: some View {
        GeometryReader { geo in content(compact: geo.size.width < 1200) }
    }

    func content(compact: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                LinkPanel(hud: hud, onExport: onExport)
                Spacer()
                SonarView(columns: hud.sonar, bottom: hud.bottomDepth, lureDepth: hud.lureDepth)
                    .frame(width: compact ? 290 : 400, height: compact ? 190 : 250)
            }
            .padding(14)
            PhaseBanner(hud: hud)
            Spacer()
            if let l = hud.landed { LandedCard(info: l, livewell: hud.livewell) }
            if let r = hud.lossReason { LostCard(reason: r) }
            Spacer()
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    LivewellBadge(weights: hud.livewell)
                    if !compact { KeysHelp() }
                }
                Spacer()
                FightPanel(hud: hud, width: compact ? 340 : 430)
                RodBendView(bend: hud.rodBend, pitch: hud.rodPitch)
                    .frame(width: compact ? 130 : 190, height: compact ? 110 : 150)
            }
            .padding(14)
        }
        .foregroundColor(.white)
        .font(.system(size: 13, weight: .medium, design: .rounded))
    }
}

struct LinkPanel: View {
    let hud: HUDState
    let onExport: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("BASS CAST  ·  phone-as-pole prototype").font(.system(size: 15, weight: .heavy, design: .rounded))
            Text("Lantern Hollow Lake (fictional)  ·  largemouth only  ·  7:00 AM").font(.system(size: 11)).opacity(0.8)
            HStack(spacing: 6) {
                Circle().fill(hud.rodPaired ? (hud.rodSimulated ? Color.orange : Color.green) : Color.gray).frame(width: 9, height: 9)
                Text(hud.rodSource).lineLimit(2)
            }
            Text(hud.linkStatus).font(.system(size: 11)).opacity(0.75).lineLimit(2)
            if let m = hud.latency.medianMs, let p = hud.latency.p95Ms {
                Text(String(format: "Latency one-way (RTT/2): median %.2f ms · p95 %.2f ms · n=%d", m, p, hud.latency.count))
                    .foregroundColor(p < 20 ? .green : .orange)
                Text(p < 20 ? "Under the 20 ms target" : "Over the 20 ms target").font(.system(size: 11)).opacity(0.8)
            } else {
                Text("Latency: no rod packets yet").opacity(0.7)
            }
            if let ph = hud.phoneLatency, let m = ph.medianMs, let p = ph.p95Ms {
                Text(String(format: "Rod side: median %.2f ms · p95 %.2f ms", m, p)).font(.system(size: 11)).opacity(0.8)
            }
            HStack {
                Button("Export latency JSON (L)", action: onExport).buttonStyle(.bordered).controlSize(.small)
                if let path = hud.exportedPath { Text(path).font(.system(size: 10)).lineLimit(1).opacity(0.7) }
            }
            if let note = hud.proofNote { Text(note).font(.system(size: 11, weight: .bold)).foregroundColor(.orange) }
        }
        .padding(10)
        .background(panelBG)
        .cornerRadius(10)
        .frame(maxWidth: 440, alignment: .leading)
    }
}

struct PhaseBanner: View {
    let hud: HUDState
    var body: some View {
        VStack(spacing: 4) {
            Text(hud.flash ?? hud.phase.label)
                .font(.system(size: hud.flash != nil || hud.phase == .bite ? 30 : 20, weight: .heavy, design: .rounded))
                .foregroundColor(hud.flash == "HOOK SET!" || hud.phase == .bite ? .yellow : (hud.flash == "BREAK-OFF" ? .red : .white))
            if hud.phase == .retrieve || hud.phase == .lureFlight, let d = hud.castDistance {
                Text(String(format: "Cast %.1f m%@", d, hud.following > 0 ? "  ·  a bass is following the lure" : "")).font(.system(size: 13))
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(panelBG)
        .cornerRadius(12)
    }
}

struct LandedCard: View {
    let info: LandedInfo
    let livewell: [Double]
    var body: some View {
        VStack(spacing: 6) {
            Text("LANDED").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundColor(.green)
            Text(String(format: "Largemouth bass  %.2f lb", info.weight)).font(.system(size: 34, weight: .heavy, design: .rounded))
            Text(String(format: "%.1f in  ·  into the livewell", info.lengthIn)).font(.system(size: 15))
            Text(String(format: "Livewell: %d fish · %.2f lb total", livewell.count, livewell.reduce(0, +))).font(.system(size: 15, weight: .bold))
        }
        .padding(20).background(panelBG).cornerRadius(16)
    }
}

struct LostCard: View {
    let reason: String
    var body: some View {
        Text(reason).font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundColor(.red)
            .padding(18).background(panelBG).cornerRadius(14)
    }
}

struct LivewellBadge: View {
    let weights: [Double]
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "fish.fill")
            Text(String(format: "Livewell: %d fish · %.2f lb", weights.count, weights.reduce(0, +))).font(.system(size: 14, weight: .bold))
        }
        .padding(10).background(panelBG).cornerRadius(10)
    }
}

struct KeysHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("No phone? Keyboard rod:").font(.system(size: 11, weight: .bold))
            Text("Space hold/release = bail + swing / flick   ←/→ aim   ↑/↓ rod tip").font(.system(size: 11))
            Text("R crank · E crank fast · J set hook · [ ] drag · W/S/A/D trolling motor").font(.system(size: 11))
        }
        .padding(8).background(panelBG).cornerRadius(8).opacity(0.9)
    }
}

struct Meter: View {
    let title: String
    let value: Double        // 0...1 (may exceed 1)
    let text: String
    let color: Color
    var marker: Double? = nil
    var markerLabel = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(title).font(.system(size: 11, weight: .bold)); Spacer(); Text(text).font(.system(size: 11)) }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.15))
                    RoundedRectangle(cornerRadius: 4).fill(color).frame(width: g.size.width * CGFloat(clamp(value, 0, 1)))
                    if let m = marker {
                        Rectangle().fill(Color.white).frame(width: 2).offset(x: g.size.width * CGFloat(clamp(m, 0, 1)) - 1)
                        Text(markerLabel).font(.system(size: 9, weight: .bold)).offset(x: g.size.width * CGFloat(clamp(m, 0, 1)) + 3, y: -12)
                    }
                }
            }
            .frame(height: 12)
        }
    }
}

struct FightPanel: View {
    let hud: HUDState
    var width: CGFloat = 430
    var body: some View {
        let tn = hud.tensionN / hud.lineStrengthN
        let tColor: Color = tn > 0.85 ? .red : (tn > 0.55 ? .yellow : .green)
        VStack(alignment: .leading, spacing: 10) {
            Meter(title: "LINE TENSION", value: tn,
                  text: String(format: "%.1f N (%.1f lb)%@", hud.tensionN, hud.tensionN / 4.448, hud.slipping ? "  · drag slipping" : ""),
                  color: tColor, marker: hud.dragN / hud.lineStrengthN, markerLabel: "DRAG")
            Meter(title: "BASS STAMINA", value: hud.stamina, text: String(format: "%.0f%%", hud.stamina * 100), color: .cyan)
            HStack(spacing: 16) {
                Text(String(format: "Drag %.1f lb", hud.dragN / 4.448))
                Text("Line 12 lb test")
                Text(String(format: "Crank %.1f rev/s", hud.crank))
                Text(String(format: "Haptic %.0f%% @ %.0f Hz", hud.hapticIntensity * 100, hud.hapticPulseHz))
            }
            .font(.system(size: 11))
        }
        .padding(10)
        .frame(width: width)
        .background(panelBG)
        .cornerRadius(10)
    }
}

/// 2D rod bend gauge: the rod curves toward the fish as tension climbs.
struct RodBendView: View {
    let bend: Double
    let pitch: Double
    var body: some View {
        VStack(spacing: 2) {
            Canvas { ctx, size in
                let butt = CGPoint(x: 18, y: size.height - 14)
                let angle = clamp(pitch, -0.2, 1.5)
                let len = min(size.width, size.height) * 1.05
                var path = Path()
                path.move(to: butt)
                var p = butt
                let n = 16
                for i in 1...n {
                    let u = Double(i) / Double(n)
                    let a = angle - bend * 1.6 * u * u
                    p = CGPoint(x: p.x + CGFloat(cos(a)) * len / CGFloat(n), y: p.y - CGFloat(sin(a)) * len / CGFloat(n))
                    path.addLine(to: p)
                }
                ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                var line = Path(); line.move(to: p); line.addLine(to: CGPoint(x: size.width, y: size.height - 4))
                ctx.stroke(line, with: .color(.white.opacity(0.5)), lineWidth: 1)
            }
            Text(String(format: "ROD BEND %.0f%%", bend * 100)).font(.system(size: 11, weight: .bold))
        }
        .padding(8)
        .background(panelBG)
        .cornerRadius(10)
    }
}

/// Lowrance-style scrolling 2D sonar, simulated from the game state (labelled as such).
struct SonarView: View {
    let columns: [SonarColumn]
    let bottom: Double
    let lureDepth: Double?
    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                let maxDepth = bottom < 4.5 ? 6.0 : (bottom < 9 ? 12.0 : 18.0)   // auto-range like a real unit
                let top: CGFloat = 26
                let h = size.height - top
                func y(_ d: Double) -> CGFloat { top + CGFloat(d / maxDepth) * h }
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.02, green: 0.07, blue: 0.22)))
                for d in stride(from: maxDepth / 6, through: maxDepth, by: maxDepth / 6) {
                    var l = Path(); l.move(to: CGPoint(x: 0, y: y(d))); l.addLine(to: CGPoint(x: size.width, y: y(d)))
                    ctx.stroke(l, with: .color(.white.opacity(0.12)), lineWidth: 1)
                    ctx.draw(Text(String(format: "%.0f", d)).font(.system(size: 9)).foregroundColor(.white.opacity(0.6)), at: CGPoint(x: size.width - 10, y: y(d) - 6))
                }
                let colW: CGFloat = 2
                let n = columns.count
                for (i, c) in columns.enumerated() {
                    let x = size.width - CGFloat(n - i) * colW
                    if x < 0 { continue }
                    ctx.fill(Path(CGRect(x: x, y: y(c.bottom), width: colW, height: 3)), with: .color(Color(red: 1, green: 0.85, blue: 0.2)))
                    ctx.fill(Path(CGRect(x: x, y: y(c.bottom) + 3, width: colW, height: 5)), with: .color(Color(red: 0.9, green: 0.35, blue: 0.1)))
                    ctx.fill(Path(CGRect(x: x, y: y(c.bottom) + 8, width: colW, height: size.height)), with: .color(Color(red: 0.35, green: 0.15, blue: 0.08)))
                    for r in c.returns {
                        let col = r.strength > 0.6 ? Color(red: 1, green: 0.25, blue: 0.1) : Color(red: 1, green: 0.85, blue: 0.2)
                        ctx.fill(Path(CGRect(x: x, y: y(r.depth) - 2, width: colW + 1, height: 4)), with: .color(col))
                    }
                    if let l = c.lureDepth {
                        ctx.fill(Path(CGRect(x: x, y: y(l) - 1, width: colW, height: 2)), with: .color(.green))
                    }
                }
            }
            HStack {
                Text(String(format: "%.1f m", bottom)).font(.system(size: 18, weight: .heavy, design: .monospaced))
                Spacer()
                Text("2D SONAR · SIMULATED from game state").font(.system(size: 10, weight: .bold)).foregroundColor(.orange)
            }
            .padding(.horizontal, 6).padding(.top, 3)
        }
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.3), lineWidth: 1))
    }
}
