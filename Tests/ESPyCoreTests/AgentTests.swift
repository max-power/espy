import XCTest
@testable import ESPyCore

final class AgentTests: XCTestCase {
    private var folder: URL!
    private var calls: [[String]] = []
    private var failing: String?

    private let board = Device(port: "/dev/cu.test1", vendorID: Device.espressifVendorID, productID: 0x1001,
                               usbSerial: "AA:BB:CC:DD:EE:FF", productName: nil)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let build = folder.appendingPathComponent("blink/build")
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        try Data(count: 64).write(to: build.appendingPathComponent("app.bin"))
        try Data(#"{"project_name":"blink"}"#.utf8).write(to: build.appendingPathComponent("project_description.json"))
        try Data(#"{"write_flash_args":[],"flash_files":{"0x10000":"app.bin"},"extra_esptool_args":{"chip":"esp32s3"}}"#.utf8)
            .write(to: build.appendingPathComponent("flasher_args.json"))
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// Tools that see only the given boards and run no program.
    private func tools(_ devices: [Device]) -> AgentTools {
        var tools = AgentTools()
        tools.folder = folder
        tools.scan = { devices }
        tools.esptool = Esptool(executable: URL(fileURLWithPath: "/nowhere/esptool"))
        tools.waitForPort = { _ in }
        tools.run = { [unowned self] _, arguments, _ in
            calls.append(arguments)
            if let failing, arguments.contains(failing) { return (1, ["it broke"]) }
            if arguments.contains("read-flash") {
                try Data(count: 1 << 20).write(to: URL(fileURLWithPath: arguments.last!))
            }
            return (0, [])
        }
        return tools
    }

    private var store: BoardStore { BoardStore(url: folder.appendingPathComponent("boards.json")) }
    private var backups: BackupStore { BackupStore(root: folder.appendingPathComponent("Backups")) }
    private var project: String { folder.appendingPathComponent("blink").path }
    private var steps: [String] { calls.compactMap { $0.first { ["read-flash", "write-flash", "run"].contains($0) } } }

    private func remember(_ firmware: String) {
        var store = store
        var record = BoardRecord()
        record.nickname = "Desk"
        record.lastFlashedProject = firmware
        store[board.id] = record
    }

    func testTellsTheAppWhatItIsDoing() throws {
        let locks = folder.appendingPathComponent("locks")
        var tools = tools([board])
        var during: [AgentActivity] = []
        tools.run = { [unowned self] _, arguments, heard in
            if arguments.contains("write-flash") { heard("Writing at 0x00010000 50.0%") }
            if arguments.contains("read-flash") {
                try Data(count: 1 << 20).write(to: URL(fileURLWithPath: arguments.last!))
            }
            heard("a line of output")
            during.append(try XCTUnwrap(AgentActivity.read(port: board.port, folder: locks)))
            return (0, [])
        }

        _ = try tools.flash(board: board.port, project: project, replacing: nil)

        // The backup first, then the flash: two steps of one job.
        XCTAssertEqual(during.map(\.title), ["Backing up", "Flashing blink"])
        XCTAssertEqual(Set(during.map(\.id)).count, 1)
        XCTAssertEqual(during.map(\.state), [.running, .running])
        let after = try XCTUnwrap(AgentActivity.read(port: board.port, folder: locks))
        XCTAssertEqual(after.state, .succeeded)
        XCTAssertEqual(after.progress, 0.5)
        XCTAssertFalse(after.output.contains { $0.contains("Writing at") })
    }

    func testTellsTheAppWhenAJobFails() throws {
        failing = "read-flash"

        XCTAssertThrowsError(try tools([board]).backUp(board: board.port))

        let after = try XCTUnwrap(AgentActivity.read(port: board.port, folder: folder.appendingPathComponent("locks")))
        XCTAssertEqual(after.state, .failed)
        XCTAssertTrue(after.output.contains("it broke"))
    }

    func testLeavesARaspberryPiBoardAlone() throws {
        let pico = Device(port: "/dev/cu.test2", vendorID: Device.raspberryPiVendorID, productID: 0x000A,
                          usbSerial: "415034543833370D", productName: "Pico")
        let tools = tools([pico])

        XCTAssertTrue(tools.listBoards().contains("not an ESP32"))
        XCTAssertThrowsError(try tools.flash(board: pico.port, project: project, replacing: nil))
        XCTAssertThrowsError(try tools.backUp(board: pico.port))
        XCTAssertThrowsError(try tools.readLog(board: pico.port, seconds: 1, restart: true))
        XCTAssertTrue(calls.isEmpty)
    }

    func testAsksBeforeReplacingAnotherProjectAndBacksUpFirst() throws {
        remember("clock")
        let tools = tools([board])

        XCTAssertThrowsError(try tools.flash(board: "desk", project: project, replacing: nil)) {
            XCTAssertTrue($0.localizedDescription.contains("replacing set to \"clock\""))
        }
        XCTAssertEqual(steps, [])

        _ = try tools.flash(board: "desk", project: project, replacing: "clock")
        XCTAssertEqual(steps, ["read-flash", "write-flash"])
        XCTAssertEqual(store[board.id].lastFlashedProject, "blink")
        XCTAssertEqual(store[board.id].nickname, "Desk")

        // Same project again, with a backup on hand: nothing to ask, nothing to copy.
        calls = []
        _ = try tools.flash(board: "aa:bb:cc:dd:ee:ff", project: nil, replacing: nil)
        XCTAssertEqual(steps, ["write-flash"])
    }

    func testDoesNotFlashWhenTheBackupFails() throws {
        failing = "read-flash"
        XCTAssertThrowsError(try tools([board]).flash(board: board.port, project: project, replacing: nil))
        XCTAssertEqual(steps, ["read-flash"])
        XCTAssertEqual(backups.list(for: board.id), [])
    }

    func testNeverGuessesTheBoard() throws {
        XCTAssertThrowsError(try tools([board]).backUp(board: "kitchen")) {
            XCTAssertTrue($0.localizedDescription.contains("Plugged in: Board …ee:ff"))
        }
        XCTAssertEqual(steps, [])
    }

    func testLeavesABusyPortAlone() throws {
        let locks = folder.appendingPathComponent("locks")
        var held = PortClaim(port: board.port, folder: locks)
        XCTAssertNotNil(held)
        XCTAssertNil(PortClaim(port: board.port, folder: locks))
        XCTAssertThrowsError(try tools([board]).backUp(board: board.port))
        XCTAssertEqual(steps, [])
        held = nil
        XCTAssertNotNil(PortClaim(port: board.port, folder: locks))
    }

    func testReadsWhatTheBoardPrints() throws {
        var master: Int32 = 0, slave: Int32 = 0
        var name = [CChar](repeating: 0, count: 128)
        XCTAssertEqual(openpty(&master, &slave, &name, nil, nil), 0)
        defer { close(master); close(slave) }
        let pty = Device(port: String(cString: name), vendorID: Device.espressifVendorID, productID: 0x1001,
                         usbSerial: nil, productName: nil)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
            let text = "I (1) main: hello\r\n"
            _ = text.withCString { write(master, $0, strlen($0)) }
        }
        let log = try tools([pty]).readLog(board: pty.port, seconds: 1, restart: false)
        XCTAssertTrue(log.contains("I (1) main: hello"), log)
    }

    func testTwoWritersKeepEachOthersBoards() {
        var app = store, agent = store
        app["one"].nickname = "One"
        agent["two"].nickname = "Two"
        app["three"].nickname = "Three"
        XCTAssertEqual(["one", "two", "three"].map { store[$0].nickname }, ["One", "Two", "Three"])
    }

    func testSetupTextSurvivesSpacesInThePath() {
        XCTAssertEqual(AgentSetup.connect(server: "/Applications/ESPY.app/Contents/MacOS/espy-mcp"),
                       "claude mcp add --scope user espy -- /Applications/ESPY.app/Contents/MacOS/espy-mcp")
        XCTAssertTrue(AgentSetup.connect(server: "/My Apps/espy-mcp").hasSuffix("-- '/My Apps/espy-mcp'"))
        XCTAssertTrue(AgentSetup.settings(server: "/My Apps/espy-mcp").contains("\"/My Apps/espy-mcp\""))
    }

    func testSpeaksTheProtocol() throws {
        let server = MCPServer(tools: tools([]))
        func ask(_ line: String) -> [String: Any]? {
            server.reply(to: line).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
        }
        let hello = ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#)
        XCTAssertEqual((hello?["result"] as? [String: Any])?["protocolVersion"] as? String, "2025-03-26")
        XCTAssertNil(server.reply(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))

        let listed = ask(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let names = ((listed?["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        XCTAssertEqual(names, ["list_boards", "read_log", "flash", "back_up"])

        let called = server.reply(to: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_boards"}}"#)
        XCTAssertTrue(called?.contains("No board is plugged in.") == true)
        let failed = ask(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"back_up","arguments":{}}}"#)
        XCTAssertEqual((failed?["result"] as? [String: Any])?["isError"] as? Bool, true)
        let erase = ask(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"erase"}}"#)
        XCTAssertEqual((erase?["error"] as? [String: Any])?["code"] as? Int, -32602)
        XCTAssertEqual((ask("nonsense")?["error"] as? [String: Any])?["code"] as? Int, -32700)
    }
}
