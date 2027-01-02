import Foundation

/// The Model Context Protocol over standard input and output: one JSON message per line.
public struct MCPServer {
    private let tools: AgentTools

    public init(tools: AgentTools) { self.tools = tools }

    /// The answer to one line from the client; nil for messages that get none.
    public func reply(to line: String) -> String? {
        guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else {
            return encode(["id": NSNull(), "error": ["code": -32700, "message": "Not a JSON message"]])
        }
        // Notifications carry no id and expect nothing back.
        guard let id = message["id"], let method = message["method"] as? String else { return nil }
        let parameters = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            return encode(["id": id, "result": [
                "protocolVersion": parameters["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "espy", "version": "0.2.5"],
                "instructions": "ESP32 boards plugged into this Mac. Call list_boards first. After flashing, "
                    + "check the result with read_log. Build with idf.py; this server does not build.",
            ]])
        case "ping":
            return encode(["id": id, "result": [String: Any]()])
        case "tools/list":
            return encode(["id": id, "result": ["tools": Self.tools]])
        case "tools/call":
            let name = parameters["name"] as? String ?? ""
            let arguments = parameters["arguments"] as? [String: Any] ?? [:]
            guard Self.tools.contains(where: { $0["name"] as? String == name }) else {
                return encode(["id": id, "error": ["code": -32602, "message": "Unknown tool \(name)"]])
            }
            var text: String
            var failed = false
            do {
                text = try call(name, arguments)
            } catch {
                text = error.localizedDescription
                failed = true
            }
            return encode(["id": id, "result": ["content": [["type": "text", "text": text]], "isError": failed]])
        default:
            return encode(["id": id, "error": ["code": -32601, "message": "Unknown method \(method)"]])
        }
    }

    private func call(_ name: String, _ arguments: [String: Any]) throws -> String {
        if name == "list_boards" { return tools.listBoards() }
        guard let board = arguments["board"] as? String else { throw FlashError("Say which board.") }
        switch name {
        case "read_log":
            return try tools.readLog(board: board,
                                     seconds: (arguments["seconds"] as? NSNumber)?.doubleValue ?? 8,
                                     restart: arguments["restart"] as? Bool ?? false)
        case "flash":
            return try tools.flash(board: board, project: arguments["project"] as? String,
                                   replacing: arguments["replacing"] as? String)
        default:
            return try tools.backUp(board: board)
        }
    }

    private func encode(_ body: [String: Any]) -> String? {
        var message = body
        message["jsonrpc"] = "2.0"
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        return (try? JSONSerialization.data(withJSONObject: message, options: options))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static var tools: [[String: Any]] {
        func tool(_ name: String, _ description: String, _ properties: [String: Any] = [:],
                  required: [String] = []) -> [String: Any] {
            ["name": name, "description": description,
             "inputSchema": ["type": "object", "properties": properties, "required": required] as [String: Any]]
        }
        let board = ["type": "string", "description": "The board's name, MAC or port, as list_boards gives it"]
        return [
            tool("list_boards", "The plugged-in ESP32 boards: name, MAC, port, the firmware each one runs, its "
                 + "project folder and backups. Does not touch the boards."),
            tool("read_log", "Listens to a board's serial output for a while, with crash backtraces decoded.",
                 ["board": board,
                  "seconds": ["type": "number", "description": "How long to listen, 1 to 60. Default 8."],
                  "restart": ["type": "boolean", "description": "Restart the board first, to see it boot."]],
                 required: ["board"]),
            tool("flash", "Writes a built ESP-IDF project to a board. Backs the board up first if it has no "
                 + "backup, or is about to get a different project.",
                 ["board": board,
                  "project": ["type": "string", "description": "Project or build folder. Default: the one chosen in ESPY."],
                  "replacing": ["type": "string", "description": "Needed when the board runs another project: that "
                                + "project's name. Only set it after the user has agreed."]],
                 required: ["board"]),
            tool("back_up", "Saves a board's whole flash to a file. Restarts the board; takes a few minutes.",
                 ["board": board], required: ["board"]),
        ]
    }
}
