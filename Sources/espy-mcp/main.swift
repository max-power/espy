import ESPyCore
import Foundation

var tools = AgentTools()
// In the app bundle the script sits in Resources, beside the folder of this program.
if let program = Bundle.main.executableURL?.resolvingSymlinksInPath() {
    let script = program.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/read_flash.py")
    if FileManager.default.fileExists(atPath: script.path) { tools.backupScript = script }
}

let server = MCPServer(tools: tools)
while let line = readLine() {
    if let reply = server.reply(to: line) {
        print(reply)
        fflush(stdout)
    }
}
