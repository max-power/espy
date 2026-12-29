import SwiftUI

@main
struct ESPBenchApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("ESP Bench", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 960, height: 640)
        .windowToolbarStyle(.unified(showsTitle: false))
    }
}
