import SwiftUI

@main
struct BassCastRodApp: App {
    @StateObject private var model = RodModel()
    var body: some Scene {
        WindowGroup {
            RodView(model: model)
                .onAppear { model.start() }
                .preferredColorScheme(.dark)
        }
    }
}
