import Foundation

/// What to type or paste to connect a coding agent to the server inside the app.
public enum AgentSetup {
    public static let check = "claude mcp get espy"
    public static let disconnect = "claude mcp remove espy -s user"

    public static func connect(server: String) -> String {
        "claude mcp add --scope user espy -- " + shellQuoted(server)
    }

    /// The entry other MCP clients take in their settings file.
    public static func settings(server: String) -> String {
        let entry = ["mcpServers": ["espy": ["command": server]]]
        let data = try? JSONSerialization.data(withJSONObject: entry, options: [.prettyPrinted, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func shellQuoted(_ path: String) -> String {
        let plain = path.allSatisfy { $0.isLetter || $0.isNumber || "/._-".contains($0) }
        return plain ? path : "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
