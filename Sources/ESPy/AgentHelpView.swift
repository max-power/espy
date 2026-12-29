import ESPyCore
import SwiftUI

/// The Help menu's item.
struct AgentHelpButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Connecting Coding Agents") { openWindow(id: "agents") }
    }
}

struct AgentHelpView: View {
    /// Where the server is in the copy of the app that is running.
    private let server = Bundle.main.executableURL?.deletingLastPathComponent()
        .appendingPathComponent("espy-mcp").path ?? "/Applications/ESPy.app/Contents/MacOS/espy-mcp"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("An agent such as Claude Code can list your boards, read their logs, flash them and back them up. "
                 + "It cannot erase or restore.")

            heading("Connect")
            Text("For Claude Code, run this in Terminal:")
            CommandBox(text: AgentSetup.connect(server: server))
            Text("Check that it says Connected, then start a new session:")
            CommandBox(text: AgentSetup.check)
            Text("Other MCP clients usually take this in their settings file:")
            CommandBox(text: AgentSetup.settings(server: server))
            if !server.hasPrefix("/Applications/") {
                note("This copy of ESPy is not in Applications. If you move it, connect again.")
            }

            heading("Disconnect")
            Text("For Claude Code:")
            CommandBox(text: AgentSetup.disconnect)
            Text("In other clients, delete the espy entry and restart the client.")
            note("An open session may keep ESPy's tools until it ends. An agent with a terminal can still run "
                 + "idf.py itself.")

            heading("While an agent works")
            Text("The serial monitor pauses and reconnects afterwards. If it stays paused, end that agent's session, "
                 + "but not during a flash, which would leave the board half written.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 540, alignment: .leading)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title3.weight(.semibold)).padding(.top, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }
}

/// Something to paste elsewhere, with a button that copies it.
private struct CommandBox: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(title: "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            }
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
    }
}
