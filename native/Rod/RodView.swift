import SwiftUI
import BassCastCore

struct RodView: View {
    @ObservedObject var model: RodModel

    var body: some View {
        VStack(spacing: 14) {
            header
            tensionBar
            HStack(spacing: 12) {
                bailButton
                VStack(spacing: 8) {
                    Text("DRAG").font(.caption.bold())
                    Slider(value: Binding(get: { model.drag }, set: { model.setDrag($0) }), in: 0...1)
                    Text(String(format: "%.1f lb", model.drag * 62 / 4.448)).font(.caption)
                }
                .frame(maxWidth: .infinity)
            }
            crankPad
            manualConnect
        }
        .padding()
        .background(Color(red: 0.04, green: 0.07, blue: 0.10).ignoresSafeArea())
        .foregroundColor(.white)
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack {
                Text("BASS CAST ROD").font(.headline.weight(.heavy))
                Spacer()
                Circle().fill(model.paired ? Color.green : Color.gray).frame(width: 10, height: 10)
            }
            Text(model.status).font(.caption).frame(maxWidth: .infinity, alignment: .leading).lineLimit(2)
            HStack {
                Text("Latency (RTT/2): \(model.latencyText)").font(.caption2)
                Spacer()
                Text(String(format: "Rod %.0f°", model.pitchDeg)).font(.caption2.monospacedDigit())
            }
            Text(model.phase.label).font(.title3.weight(.bold)).foregroundColor(model.phase == .bite ? .yellow : .white)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            if !model.hapticsAvailable { Text("Haptics not available on this device (the simulator has no Taptic Engine)").font(.caption2).foregroundColor(.orange) }
        }
    }

    private var tensionBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "LINE TENSION %.0f%%", model.tension * 100)).font(.caption.bold())
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.15))
                    RoundedRectangle(cornerRadius: 5).fill(model.tension > 0.85 ? Color.red : (model.tension > 0.55 ? Color.yellow : Color.green))
                        .frame(width: g.size.width * CGFloat(min(model.tension, 1)))
                }
            }
            .frame(height: 14)
        }
    }

    private var bailButton: some View {
        Circle()
            .fill(model.bailHeld ? Color.orange : Color.orange.opacity(0.35))
            .overlay(Text(model.bailHeld ? "SWING\nBACK,\nFLICK,\nLET GO" : "HOLD\nBAIL\nTO CAST").font(.footnote.bold()).multilineTextAlignment(.center))
            .frame(width: 130, height: 130)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !model.bailHeld { model.setBail(true) } }
                .onEnded { _ in model.setBail(false) })
    }

    private var crankPad: some View {
        RoundedRectangle(cornerRadius: 22)
            .fill(Color.white.opacity(0.08))
            .overlay(
                VStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 40))
                    Text("SWIPE TO CRANK").font(.headline)
                    Text(String(format: "%.1f rev/s", model.crank)).font(.title2.monospacedDigit().bold())
                    Text("Tilt the phone up to raise the rod tip. On a bite, jerk it up hard.").font(.caption2).opacity(0.7).multilineTextAlignment(.center)
                }.padding()
            )
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in model.swipe(at: v.location) }
                .onEnded { _ in model.endSwipe() })
            .frame(maxHeight: .infinity)
    }

    private var manualConnect: some View {
        HStack {
            TextField("Mac IP (cable / hotspot fallback)", text: $model.manualHost)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
            Button("Connect") { model.connectManual() }.buttonStyle(.bordered)
        }
        .font(.caption)
    }
}
