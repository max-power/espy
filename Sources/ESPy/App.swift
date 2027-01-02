import ESPyCore
import SwiftUI

@main
struct ESPyApp: App {
    @State private var model = AppModel()

    init() { EarlierSettings.adopt() }

    var body: some Scene {
        Window("ESPY", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 760, minHeight: 480)
                .onAppear { BoardColor.chosen.showInDock() }
        }
        .defaultSize(width: 960, height: 640)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .appInfo) { AboutButton() }
            CommandGroup(replacing: .help) { AgentHelpButton() }
        }

        Window("About ESPY", id: "about") {
            AboutView()
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        // Only the menu item above opens it.
        .commandsRemoved()

        Window("Coding Agents", id: "agents") { AgentHelpView() }
            .windowResizability(.contentSize)
            .commandsRemoved()
    }
}
