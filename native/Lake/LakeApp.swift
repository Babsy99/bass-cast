import SwiftUI
import AppKit

@main
struct BassCastLakeApp: App {
    @StateObject private var controller = GameController(proofDir: ProofRunner.proofDirFromArguments())

    var body: some Scene {
        WindowGroup("Bass Cast Lake") {
            LakeRootView(controller: controller)
                .frame(minWidth: 1100, minHeight: 700)
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                    if controller.proof != nil, let w = NSApp.windows.first, let screen = w.screen ?? NSScreen.main {
                        w.setFrame(screen.visibleFrame, display: true)
                        w.makeKeyAndOrderFront(nil)
                    }
                }
        }
        .windowStyle(.titleBar)
    }
}

struct LakeRootView: View {
    @ObservedObject var controller: GameController
    var body: some View {
        ZStack {
            SceneKitContainer(view: controller.scnView).ignoresSafeArea()
            HUDView(hud: controller.hud, onExport: { controller.exportLatency() })
        }
        .background(Color.black)
    }
}

struct SceneKitContainer: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
