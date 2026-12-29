import XCTest
@testable import ESPyCore

final class ESPyCoreTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func write(_ path: String, _ data: Data) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    private func makeBuild(encrypted: String = "false") throws {
        let json = """
        {"write_flash_args": ["--flash-mode", "dio"],
         "flash_files": {"0x10000": "app.bin", "0x0": "bootloader/bootloader.bin"},
         "app": {"encrypted": "\(encrypted)"},
         "extra_esptool_args": {"chip": "esp32s3", "before": "default-reset", "after": "hard-reset", "stub": true}}
        """
        try write("build/flasher_args.json", Data(json.utf8))
        try write("build/project_description.json", Data(#"{"project_name": "demo"}"#.utf8))
        try write("build/app.bin", Data(count: 3000))
        try write("build/bootloader/bootloader.bin", Data(count: 1000))
    }

    func testRaspberryPiBoardsAreToldFromItsSerialAdapters() {
        func device(_ product: Int) -> Device {
            Device(port: "/dev/cu.x", vendorID: Device.raspberryPiVendorID, productID: product,
                   usbSerial: nil, productName: "Pico")
        }
        XCTAssertTrue(device(0x000A).isRaspberryPi)
        XCTAssertTrue(device(0x0009).isRaspberryPi)
        XCTAssertFalse(device(0x000C).isRaspberryPi)
        XCTAssertEqual(device(0x000A).kind, "Raspberry Pi board")
    }

    func testMACComesFromEspressifSerialNumberOnly() {
        func device(_ vendor: Int, _ serial: String?) -> Device {
            Device(port: "/dev/cu.x", vendorID: vendor, productID: 0x1001, usbSerial: serial, productName: nil)
        }
        XCTAssertEqual(device(0x303A, "AA:BB:CC:DD:EE:FF").mac, "aa:bb:cc:dd:ee:ff")
        XCTAssertEqual(device(0x303A, "AA:BB:CC:DD:EE:FF").id, "aa:bb:cc:dd:ee:ff")
        XCTAssertNil(device(0x303A, "123456").mac)
        XCTAssertNil(device(0x10C4, "AA:BB:CC:DD:EE:FF").mac)
        XCTAssertEqual(device(0x10C4, "0001").id, "usb:10c4:1001:0001")
    }

    func testPlanFromProjectOrBuildFolder() throws {
        try makeBuild()
        let plan = try FlashPlan.load(from: folder)
        XCTAssertEqual(plan, try FlashPlan.load(from: folder.appendingPathComponent("build")))
        XCTAssertEqual(plan.project, "demo")
        XCTAssertEqual(plan.segments.map(\.offset), [0, 0x10000])
        let arguments = plan.esptoolArguments(port: "/dev/cu.x", baud: 460_800)
        XCTAssertEqual(Array(arguments.prefix(13)), [
            "--chip", "esp32s3", "--port", "/dev/cu.x", "--baud", "460800",
            "--before", "default-reset", "--after", "hard-reset", "write-flash", "--flash-mode", "dio"])
        XCTAssertEqual(arguments[13], "0x0")
        XCTAssertEqual(arguments[15], "0x10000")
    }

    func testPlanRefusesMissingFilesAndEncryption() throws {
        XCTAssertThrowsError(try FlashPlan.load(from: folder))
        try makeBuild(encrypted: "true")
        XCTAssertThrowsError(try FlashPlan.load(from: folder))
        try makeBuild()
        try FileManager.default.removeItem(at: folder.appendingPathComponent("build/app.bin"))
        XCTAssertThrowsError(try FlashPlan.load(from: folder))
    }

    func testOverallProgressWeighsFilesBySize() throws {
        try makeBuild()
        let plan = try FlashPlan.load(from: folder)
        XCTAssertEqual(plan.progress(forLine: "Writing at 0x00000000 [===>  ]  50.0% 250/500 bytes..."), 0.125)
        XCTAssertEqual(plan.progress(forLine: "Writing at 0x00010000 [      ]   0.0% 0/900 bytes..."), 0.25)
        XCTAssertEqual(plan.progress(forLine: "Writing at 0x00010bb8 [======] 100.0% 900/900 bytes..."), 1)
        XCTAssertNil(plan.progress(forLine: "Hash of data verified."))
    }

    func testLogBufferSplitsLinesAndStripsColour() {
        var log = LogBuffer(limit: 3)
        log.append(Data("\u{1B}[0;31mE (12) ble: bad\u{1B}[0m\r\nhal".utf8))
        XCTAssertEqual(log.lines.map(\.text), ["E (12) ble: bad"])
        XCTAssertEqual(log.lines[0].level, "E")
        XCTAssertEqual(log.partial, "hal")
        // A character split across two reads stays whole.
        let umlaut = Array("ü\n".utf8)
        log.append(Data([umlaut[0]]))
        log.append(Data(umlaut[1...]))
        XCTAssertEqual(log.lines.last?.text, "halü")
        log.append(Data("a\nb\nc\n".utf8))
        XCTAssertEqual(log.lines.map(\.text), ["a", "b", "c"])
    }

    func testBoardStoreSurvivesReloadAndKeepsBrokenFiles() throws {
        let url = folder.appendingPathComponent("boards.json")
        var store = BoardStore(url: url)
        var record = BoardRecord()
        record.nickname = "Bruto"
        store["aa"] = record
        XCTAssertEqual(BoardStore(url: url)["aa"].nickname, "Bruto")

        try Data("nonsense".utf8).write(to: url)
        XCTAssertTrue(BoardStore(url: url).records.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path + ".broken"))
    }

    func testOnlyFinishedWholeImagesAreBackups() throws {
        let store = BackupStore(root: folder.appendingPathComponent("backups"))
        let partial = try store.newPartialFile(for: "aa:bb", at: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(partial.deletingLastPathComponent().lastPathComponent, "aa-bb")
        try Data(count: 1 << 20).write(to: partial)
        XCTAssertEqual(store.list(for: "aa:bb"), [])
        let file = try store.finish(partial)
        XCTAssertEqual(store.list(for: "aa:bb").map(\.url.lastPathComponent), [file.lastPathComponent])
        XCTAssertEqual(store.list(for: "other"), [])
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)

        let short = try store.newPartialFile(for: "aa:bb")
        try Data(count: 5000).write(to: short)
        XCTAssertThrowsError(try store.finish(short))
        XCTAssertFalse(FileManager.default.fileExists(atPath: short.path))
        XCTAssertEqual(store.list(for: "aa:bb").count, 1)
    }

    func testBackupAndRestoreCommands() {
        let file = URL(fileURLWithPath: "/tmp/a.bin")
        let python = Esptool(executable: URL(fileURLWithPath: "/py"), prefix: ["-m", "esptool"])
        XCTAssertEqual(python.backupCommand(port: "p", baud: 9, to: file, script: URL(fileURLWithPath: "/r.py")),
                       ["/r.py", "p", "9", "/tmp/a.bin"])
        let standalone = Esptool(executable: URL(fileURLWithPath: "/esptool"))
        XCTAssertEqual(standalone.backupCommand(port: "p", baud: 9, to: file, script: URL(fileURLWithPath: "/r.py")),
                       ["--port", "p", "--baud", "9", "read-flash", "0", "ALL", "/tmp/a.bin"])
        XCTAssertEqual(Esptool.restoreArguments(port: "p", baud: 9, from: file),
                       ["--port", "p", "--baud", "9", "write-flash", "0x0", "/tmp/a.bin"])
        XCTAssertEqual(Esptool.progress(forLine: "Reading from 0x00400000 [=>  ]  25.0% 4194304/16777216 bytes..."), 0.25)
        XCTAssertEqual(Esptool.progress(forLine: "Writing at 0x00000000 [    ]   0.0% 0/100 bytes..."), 0)
        XCTAssertNil(Esptool.progress(forLine: "Read 16777216 bytes"))
    }

    func testInstalledEsptoolScriptRunsThroughItsPython() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("esptool-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func program(_ name: String, _ text: String) throws -> String {
            let url = folder.appendingPathComponent(name)
            try Data(text.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url.path
        }
        let python = try program("python", "")
        let script = try program("esptool", "#!\(python)\nimport esptool\n")
        XCTAssertEqual(Esptool.standalone(at: script),
                       Esptool(executable: URL(fileURLWithPath: python), prefix: ["-m", "esptool"]))
        // A shell wrapper, a missing Python and a binary are all run as they are.
        for (name, text) in [("wrapper", "#!/bin/sh\n"), ("gone", "#!\(folder.path)/no/python\n"), ("binary", "\u{0}\u{1}")] {
            let path = try program(name, text)
            XCTAssertEqual(Esptool.standalone(at: path), Esptool(executable: URL(fileURLWithPath: path)), name)
        }
    }

    func testSelectedIDFInstallationIsFound() throws {
        let json = #"""
        {"idfSelectedId": "b", "idfInstalled": [
          {"id": "a", "python": "/a", "path": "/idf-a", "activationScript": "/a.sh"},
          {"id": "b", "python": "/b", "path": "/idf-b", "activationScript": "/b.sh"}]}
        """#
        try write(".espressif/tools/eim_idf.json", Data(json.utf8))
        XCTAssertEqual(IDF.locate(home: folder), IDF(python: "/b", path: "/idf-b", activationScript: "/b.sh"))
    }

    func testActivationOutputBecomesEnvironment() {
        let environment = IDF.environment(fromActivationOutput: "PATH=/tools\nSYSTEM_PATH=/opt/homebrew/bin:/bin\nIDF_PATH=/idf\n")
        XCTAssertEqual(environment, ["PATH": "/tools:/opt/homebrew/bin:/bin", "IDF_PATH": "/idf"])
    }

    func testProjectFromProjectOrBuildFolder() throws {
        XCTAssertNil(Project(folder))
        try write("CMakeLists.txt", Data())
        let unbuilt = try XCTUnwrap(Project(folder))
        XCTAssertEqual(unbuilt.buildFolder.lastPathComponent, "build")
        try write("out/CMakeCache.txt", Data())
        let fromBuild = try XCTUnwrap(Project(folder.appendingPathComponent("out")))
        XCTAssertEqual(fromBuild.folder.standardizedFileURL.path, folder.standardizedFileURL.path)
        XCTAssertEqual(fromBuild.buildFolder.lastPathComponent, "out")
    }

    func testBuildProgressFollowsTheOuterBuild() {
        var progress = BuildProgress()
        XCTAssertEqual(progress.progress(forLine: "[100/400] Building C object"), 0.25)
        XCTAssertNil(progress.progress(forLine: "[9/90] Building C object in the bootloader"))
        XCTAssertNil(progress.progress(forLine: "ninja: no work to do."))
        XCTAssertEqual(progress.progress(forLine: "[400/400] Generating binary image"), 1)
    }

    func testCancelAlsoStopsChildProcesses() throws {
        // A surviving grandchild would keep the pipe open and delay completion.
        let started = expectation(description: "started")
        let done = expectation(description: "finished")
        let run = CommandRun(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "sleep 60 & echo up; wait"])
        try run.start(onLine: { _ in started.fulfill() }, completion: { _ in done.fulfill() })
        wait(for: [started], timeout: 5)
        run.cancel()
        wait(for: [done], timeout: 5)
    }

    func testCommandOutputSplitsOnCarriageReturns() throws {
        let done = expectation(description: "finished")
        var lines: [String] = []
        let run = CommandRun(executable: URL(fileURLWithPath: "/bin/sh"),
                             arguments: ["-c", "printf 'one\\rtwo\\n\\nthree'; printf 'four' >&2; exit 3"])
        var status: Int32 = 0
        try run.start(onLine: { lines.append($0) }, completion: { status = $0; done.fulfill() })
        wait(for: [done], timeout: 5)
        XCTAssertEqual(lines, ["one", "two", "threefour"])
        XCTAssertEqual(status, 3)
    }

    func testSerialPortReadsWritesAndCloses() throws {
        // A pseudo-terminal stands in for the board.
        var board: Int32 = 0
        var host: Int32 = 0
        var name = [CChar](repeating: 0, count: 1024)
        XCTAssertEqual(openpty(&board, &host, &name, nil, nil), 0)
        defer { Darwin.close(board) }
        Darwin.close(host)
        let path = String(cString: name)

        let received = expectation(description: "data")
        var text = ""
        let port = try SerialPort(path: path, onData: {
            text += String(decoding: $0, as: UTF8.self)
            if text.hasSuffix("\n") { received.fulfill() }
        }, onDisconnect: {})
        _ = "hello\n".withCString { Darwin.write(board, $0, 6) }
        wait(for: [received], timeout: 5)
        XCTAssertEqual(text, "hello\n")

        port.send("ping")
        var buffer = [UInt8](repeating: 0, count: 16)
        let count = Darwin.read(board, &buffer, 16)
        XCTAssertEqual(String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self), "ping")
        port.close()

        // Closing released the exclusive lock.
        try SerialPort(path: path, onData: { _ in }, onDisconnect: {}).close()
    }

    func testNotices() {
        XCTAssertEqual(Notice.finished(.flash("demo"), board: "Bruto", succeeded: true),
                       Notice(title: "Flash finished", body: "demo on Bruto"))
        XCTAssertEqual(Notice.finished(.backUp, board: "Bruto", succeeded: false)?.title, "Backup failed")
        // A cancelled job is no news, and neither is a build that goes on to flash.
        XCTAssertNil(Notice.finished(.restore, board: "Bruto", succeeded: false, cancelled: true))
        XCTAssertNil(Notice.finished(.build("demo"), board: "Bruto", succeeded: true, flashFollows: true))
        XCTAssertEqual(Notice.finished(.build("demo"), board: "Bruto", succeeded: false, flashFollows: true)?.title,
                       "Build failed")
    }

    func testLogFilter() {
        var log = LogBuffer()
        log.append(Data("I (1) ble: Connected\nW (2) ble: weak signal\nE (3) nvs: failed\nBacktrace: 0x4\nboot\n".utf8))
        func shown(_ filter: LogFilter) -> [String] { log.lines.filter(filter.matches).map(\.text) }
        XCTAssertEqual(shown(LogFilter()).count, 5)
        XCTAssertFalse(LogFilter().isActive)
        XCTAssertEqual(shown(LogFilter(severity: .warnings)),
                       ["W (2) ble: weak signal", "E (3) nvs: failed", "Backtrace: 0x4"])
        XCTAssertEqual(shown(LogFilter(severity: .errors)), ["E (3) nvs: failed", "Backtrace: 0x4"])
        XCTAssertEqual(shown(LogFilter(search: "BLE")), ["I (1) ble: Connected", "W (2) ble: weak signal"])
        XCTAssertEqual(shown(LogFilter(search: "ble", severity: .warnings)), ["W (2) ble: weak signal"])
    }

    /// An app image holding only what the reader looks at.
    private func image(_ project: String, _ version: String) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 256)
        bytes[0] = 0xE9
        bytes.replaceSubrange(0x20..<0x24, with: [0x32, 0x54, 0xCD, 0xAB])
        for (offset, text) in [(16, version), (48, project), (80, "21:26:00"), (96, "Dec 28 2026"), (112, "v6.0")] {
            let at = 0x20 + offset
            bytes.replaceSubrange(at..<at + text.utf8.count, with: Array(text.utf8))
        }
        return bytes
    }

    private func word(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8(value >> (8 * $0) & 0xFF) } }

    func testFirmwareFollowsTheOTAChoice() throws {
        var flash = [UInt8](repeating: 0xFF, count: 0x40000)
        func put(_ bytes: [UInt8], at offset: Int) { flash.replaceSubrange(offset..<offset + bytes.count, with: bytes) }
        func entry(_ type: UInt8, _ subtype: UInt8, _ offset: UInt32) -> [UInt8] {
            [0xAA, 0x50, type, subtype] + word(offset) + word(0x1000) + [UInt8](repeating: 0, count: 20)
        }
        put(entry(1, 0, 0x9000) + entry(0, 0x10, 0x10000) + entry(0, 0x11, 0x20000), at: 0x8000)
        put(image("first", "1.0"), at: 0x10000)
        put(image("second", "2.0"), at: 0x20000)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        func running() throws -> Firmware? {
            try Data(flash).write(to: file)
            return Firmware.inFlash(at: file)
        }

        // Nothing chosen yet: the first slot.
        XCTAssertEqual(try running(), Firmware(project: "first", version: "1.0",
                                               built: "Dec 28 2026 21:26:00", idfVersion: "v6.0"))
        // What the chip writes for sequence numbers 1 and 2.
        XCTAssertEqual(Partition.checksum(word(1)), 0x4743_989A)
        func choice(_ sequence: UInt32, state: UInt32 = 2) -> [UInt8] {
            word(sequence) + [UInt8](repeating: 0xFF, count: 20) + word(state) + word(Partition.checksum(word(sequence)))
        }
        put(choice(1), at: 0x9000)
        put(choice(2), at: 0xA000)
        XCTAssertEqual(try running()?.project, "second")
        // A rejected update falls back to the one before.
        put(choice(2, state: 4), at: 0xA000)
        XCTAssertEqual(try running()?.project, "first")

        XCTAssertNil(Firmware(imageStart: Data(repeating: 0xFF, count: 256)))
    }

    func testBackupsCanBeNamedAndDeleted() throws {
        let store = BackupStore(root: folder.appendingPathComponent("Backups"))
        let partial = try store.newPartialFile(for: "aa:bb")
        try Data(count: 1 << 20).write(to: partial)
        try store.finish(partial)
        var backup = try XCTUnwrap(store.list(for: "aa:bb").first)
        XCTAssertEqual(backup.name, "")

        try store.rename(backup, to: "Before the update")
        backup = try XCTUnwrap(store.list(for: "aa:bb").first)
        XCTAssertEqual(backup.name, "Before the update")
        try store.rename(backup, to: "")
        XCTAssertEqual(store.list(for: "aa:bb").first?.name, "")

        // Deleting takes the name file along. (Removed here instead of filling the real Trash.)
        try store.rename(backup, to: "old")
        try store.delete(backup) { try FileManager.default.removeItem(at: $0) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.folder(for: "aa:bb").path), [])
    }

    func testCrashReports() throws {
        XCTAssertEqual(Crash.addresses(in: "Backtrace: 0x42008a19:0x3fc9a1b0 0x40376c6c:0x3fc9a1d0 |<-CORRUPTED"),
                       ["0x42008a19", "0x40376c6c"])
        XCTAssertEqual(Crash.addresses(in: "MEPC    : 0x42000b12  RA      : 0x42000b0e  SP      : 0x3fc8f000"),
                       ["0x42000b12", "0x42000b0e"])
        XCTAssertEqual(Crash.addresses(in: "I (12) app: 0x42008a19:0x3fc9a1b0"), [])
        XCTAssertEqual(Crash.elfHash(in: "I (705) app_init: ELF file SHA256:  09E575c81f10555e..."), "09e575c81f10555e")
        XCTAssertEqual(Crash.explain("0x1: main at /p/main/a.c:3\n (inlined by) f at /idf/c/b.c:9\n0x2: ?? ??:0\n",
                                     folders: [("/p", ""), ("/idf", "esp-idf/")]),
                       ["↳ 0x1: main at main/a.c:3", "↳ (inlined by) f at esp-idf/c/b.c:9",
                        "↳ 0x2: not in this app (ROM, for example)"])

        try write("build/project_description.json",
                  Data(#"{"app_elf":"a.elf","monitor_toolprefix":"xtensa-esp32s3-elf-","project_path":"/p"}"#.utf8))
        XCTAssertNil(CrashSymbols(buildFolder: folder.appendingPathComponent("build")))
        try write("build/a.elf", Data("abc".utf8))
        let symbols = try XCTUnwrap(CrashSymbols(buildFolder: folder.appendingPathComponent("build")))
        XCTAssertEqual(symbols.tool, "xtensa-esp32s3-elf-addr2line")
        XCTAssertTrue(symbols.matches(hash: "BA7816BF8"))
        XCTAssertFalse(symbols.matches(hash: "09e575c81"))

        var log = LogBuffer()
        log.append(Data("Backtrace: x\nRebooting...\n".utf8))
        log.insert(["↳ one", "↳ two"], after: 0)
        XCTAssertEqual(log.lines.map(\.text), ["Backtrace: x", "↳ one", "↳ two", "Rebooting..."])
        XCTAssertEqual(Set(log.lines.map(\.id)).count, 4)
        XCTAssertTrue(log.lines.filter(LogFilter(severity: .errors).matches).map(\.text).contains("↳ one"))
    }

    func testDownloadedFirmwareFiles() throws {
        func image(bootloaderAt: Int, chip: UInt8, table: Bool) -> Data {
            var data = Data(repeating: 0xFF, count: 0x11000)
            var header = Data(repeating: 0, count: 24)
            header[0] = 0xE9
            header[12] = chip
            data.replaceSubrange(bootloaderAt..<bootloaderAt + 24, with: header)
            if table {
                var entry = Data(repeating: 0, count: 32)
                entry.replaceSubrange(0..<8, with: [0xAA, 0x50, 0, 0, 0, 0, 1, 0])
                data.replaceSubrange(0x8000..<0x8020, with: entry)
            }
            return data
        }
        try write("s3.bin", image(bootloaderAt: 0, chip: 9, table: true))
        let s3 = try FirmwareFile(folder.appendingPathComponent("s3.bin"))
        XCTAssertEqual(s3.chip, "esp32s3")
        XCTAssertEqual(s3.size, 0x11000)
        XCTAssertEqual(Array(s3.esptoolArguments(port: "p", baud: 9).prefix(7)),
                       ["--chip", "esp32s3", "--port", "p", "--baud", "9", "write-flash"])

        try write("esp32.bin", image(bootloaderAt: 0x1000, chip: 0, table: true))
        XCTAssertEqual(try FirmwareFile(folder.appendingPathComponent("esp32.bin")).chip, "esp32")
        try write("odd.bin", image(bootloaderAt: 0, chip: 200, table: true))
        XCTAssertThrowsError(try FirmwareFile(folder.appendingPathComponent("odd.bin")))
        try write("no-table.bin", image(bootloaderAt: 0, chip: 9, table: false))
        XCTAssertThrowsError(try FirmwareFile(folder.appendingPathComponent("no-table.bin")))
    }

    func testLogRecording() throws {
        let url = folder.appendingPathComponent("a.log")
        var log = LogBuffer()
        log.append(Data("before\n".utf8))
        let recorder = try LogRecorder(url: url, existing: log.lines.map(\.text))
        log.onLine = { recorder.write($0, at: Date(timeIntervalSince1970: 0)) }
        log.append(Data("after\nunfinished".utf8))
        log.note("unplugged")
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.first, "before")
        XCTAssertEqual(lines.dropFirst().map { String($0.dropFirst(14)) }, ["after", "unfinished", "— unplugged —"])
        XCTAssertNil(recorder.failure)
    }

    func testEasterEgg() {
        XCTAssertTrue(EasterEgg.bootLog(boards: ["Bruto K10"]).contains { $0.hasSuffix("Bruto K10 says hi") })
        XCTAssertTrue(EasterEgg.bootLog(boards: ["A", "B"]).contains { $0.hasSuffix("A, B say hi") })
        XCTAssertTrue(EasterEgg.bootLog(boards: []).contains { $0.contains("lonely") })

        let far = EasterEgg.gaze(dx: 3000, dy: 4000, reach: 5)
        XCTAssertEqual(far.x, 3, accuracy: 0.001)
        XCTAssertEqual(far.y, 4, accuracy: 0.001)
        XCTAssertEqual(EasterEgg.gaze(dx: 75, dy: 0, reach: 6).x, 3, accuracy: 0.001)
        XCTAssertEqual(EasterEgg.gaze(dx: 0, dy: 0, reach: 6).x, 0)
    }
}
