import Foundation

/// What a coding agent may do with the boards. Deliberately no erase and no restore.
public struct AgentTools {
    public var folder = AppFolder.url
    public var scan: () -> [Device] = DeviceScanner.scan
    public var esptool = Esptool.locate()
    public var idf = IDF.locate()
    /// `read_flash.py`, which reads flash without the stall in `esptool read-flash`.
    public var backupScript: URL?
    public var baud = 460_800
    /// Runs a program to its end and returns its exit status and output. Each line is also handed over as it comes.
    public var run: (URL, [String], @escaping (String) -> Void) throws
        -> (status: Int32, output: [String]) = Self.runToEnd
    /// Waits until the app has let go of a port.
    public var waitForPort: (String) throws -> Void = Self.waitUntilFree

    public init() {}

    private var backups: BackupStore { BackupStore(root: folder.appendingPathComponent("Backups")) }
    private var store: BoardStore { BoardStore(url: folder.appendingPathComponent("boards.json")) }

    // MARK: Tools

    public func listBoards() -> String {
        let devices = scan()
        if devices.isEmpty { return "No board is plugged in." }
        let store = store
        return devices.map { device in
            let record = store[device.id]
            if device.isRaspberryPi {
                return ["\(record.name(for: device))",
                        "  not an ESP32: only read_log works, without restart",
                        "  port: \(device.port)"].joined(separator: "\n")
            }
            var lines = ["\(record.name(for: device))",
                         "  MAC: \(device.mac ?? "unknown (behind a USB-UART bridge)")",
                         "  port: \(device.port)"]
            if record.erased != nil {
                lines.append("  on board: nothing, erased")
            } else if let firmware = record.firmware, let seen = record.firmwareSeen {
                lines.append("  on board: \(firmware.project) \(firmware.version), seen \(Self.stamp(seen))")
            } else {
                lines.append("  on board: not known")
            }
            lines.append("  project folder: \(record.buildFolder ?? "none chosen")")
            let saved = backups.list(for: device.id)
            lines.append("  backups: " + (saved.first.map { "\(saved.count), latest \(Self.stamp($0.date))" } ?? "none"))
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    public func readLog(board: String, seconds: Double, restart: Bool) throws -> String {
        let device = try find(board)
        if restart { try requireESP32(device) }
        return try claiming(device, "Reading the log") { job in
            if restart {
                job.step("Restarting the board")
                try esptool(["--port", device.port, "run"], doing: "Restarting the board", job: job)
                job.step("Reading the log")
            }
            let lock = NSLock()
            var received = Data()
            var live = LogBuffer()
            let port = try SerialPort(path: device.port, onData: { data in
                lock.lock()
                received.append(data)
                live.append(data)
                job.show(live.lines.suffix(200).map(\.text))
                lock.unlock()
            }, onDisconnect: {})
            Thread.sleep(forTimeInterval: min(max(seconds, 1), 60))
            port.close()

            var log = LogBuffer()
            lock.lock()
            log.append(received + Data("\n".utf8))
            lock.unlock()
            let lines = log.lines.map(\.text)
            guard lines.contains(where: { !$0.isEmpty }) else {
                return "Nothing arrived. The board may be quiet; try restart: true to see it boot."
            }
            return explainingCrashes(lines, record: store[device.id]).suffix(300).joined(separator: "\n")
        }
    }

    public func flash(board: String, project: String?, replacing: String?) throws -> String {
        let device = try find(board)
        try requireESP32(device)
        let record = store[device.id]
        let name = record.name(for: device)
        guard let chosen = project ?? record.buildFolder else {
            throw FlashError("No project is chosen for \(name). Pass its folder as project.")
        }
        let plan = try FlashPlan.load(from: URL(fileURLWithPath: chosen))

        let previous = record.erased == nil ? record.firmware?.project ?? record.lastFlashedProject : nil
        let replaces = previous != nil && previous != plan.project
        if replaces, replacing != previous {
            throw FlashError("\(name) last ran \(previous!), not \(plan.project). Nothing was done. Ask the user "
                             + "first; if they agree, call again with replacing set to \"\(previous!)\".")
        }

        return try claiming(device, "Flashing \(plan.project)") { job in
            var report: [String] = []
            // A board that is about to run something else gets a fresh copy, not just any old one.
            if replaces || backups.list(for: device.id).isEmpty {
                job.step("Backing up", progress: Esptool.progress(forLine:))
                report.append(try save(device, job: job))
            }
            job.step("Flashing \(plan.project)", progress: plan.progress(forLine:))
            try esptool(plan.esptoolArguments(port: device.port, baud: baud), doing: "Flashing", job: job)
            // Read again: the app may have renamed the board while esptool ran.
            var store = store
            var record = store[device.id]
            record.buildFolder = chosen
            record.lastFlashedProject = plan.project
            record.lastFlashed = Date()
            record.firmware = plan.segments.lazy.compactMap { Firmware.ofImage(at: $0.file) }.first
            record.firmwareSeen = record.firmware == nil ? nil : Date()
            record.erased = nil
            store[device.id] = record
            let built = plan.built.map { ", built \(Self.stamp($0))" } ?? ""
            report.append("Flashed \(plan.project) to \(name)\(built). Use read_log with restart: true to see it run.")
            return report.joined(separator: "\n")
        }
    }

    public func backUp(board: String) throws -> String {
        let device = try find(board)
        try requireESP32(device)
        return try claiming(device, "Backing up") { job in
            job.step("Backing up", progress: Esptool.progress(forLine:))
            return try save(device, job: job)
        }
    }

    // MARK: Parts

    private func requireESP32(_ device: Device) throws {
        guard device.isRaspberryPi else { return }
        throw FlashError("\(store[device.id].name(for: device)) is not an ESP32, so this cannot be done. Nothing was done.")
    }

    private func save(_ device: Device, job: ActivityReporter) throws -> String {
        guard let esptool else { throw FlashError("esptool was not found.") }
        let partial = try backups.newPartialFile(for: device.id)
        defer { try? FileManager.default.removeItem(at: partial) }
        let command = esptool.backupCommand(port: device.port, baud: baud, to: partial, script: backupScript)
        try check(try run(esptool.executable, command, job.line), doing: "Backing up")
        let firmware = Firmware.inFlash(at: partial)
        let file = try backups.finish(partial)
        var store = store
        var record = store[device.id]
        record.firmware = firmware
        record.firmwareSeen = firmware == nil ? nil : Date()
        if firmware != nil { record.erased = nil }
        store[device.id] = record
        return "Backed up \(record.name(for: device)) to \(file.path)."
    }

    private func esptool(_ arguments: [String], doing: String, job: ActivityReporter) throws {
        guard let esptool else { throw FlashError("esptool was not found.") }
        try check(try run(esptool.executable, esptool.prefix + arguments, job.line), doing: doing)
    }

    private func check(_ result: (status: Int32, output: [String]), doing: String) throws {
        guard result.status == 0 else {
            throw FlashError("\(doing) failed:\n" + result.output.suffix(15).joined(separator: "\n"))
        }
    }

    /// By name, MAC or port. Never guesses between boards.
    private func find(_ board: String) throws -> Device {
        let devices = scan()
        let store = store
        let wanted = board.lowercased()
        let matches = devices.filter { device in
            [store[device.id].name(for: device), device.id, device.port].contains { $0.lowercased() == wanted }
        }
        guard matches.count == 1 else {
            let names = devices.map { store[$0.id].name(for: $0) + " (" + ($0.mac ?? $0.port) + ")" }
            throw FlashError((matches.isEmpty ? "No plugged-in board is called \(board)." : "\(board) fits several boards.")
                             + " Plugged in: " + (names.isEmpty ? "none" : names.joined(separator: ", ")) + ".")
        }
        return matches[0]
    }

    /// Holds the port for one job, and reports the job to the app.
    private func claiming<Result>(_ device: Device, _ title: String,
                                  _ work: (ActivityReporter) throws -> Result) throws -> Result {
        let locks = folder.appendingPathComponent("locks")
        var claim: PortClaim?
        // The app holds it for an instant now and then, to see whether it is free.
        for _ in 0..<10 {
            claim = PortClaim(port: device.port, folder: locks)
            if claim != nil { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard let claim else { throw FlashError("ESPY or another agent is busy with this board. Try again later.") }
        defer { withExtendedLifetime(claim) {} }
        let job = ActivityReporter(port: device.port, locks: locks, title: title)
        do {
            try waitForPort(device.port)
            let result = try work(job)
            job.finish(.succeeded)
            return result
        } catch {
            job.finish(.failed, error.localizedDescription)
            throw error
        }
    }

    private func explainingCrashes(_ lines: [String], record: BoardRecord) -> [String] {
        var result: [String] = []
        var decoded = 0
        for (index, line) in lines.enumerated() {
            result.append(line)
            let addresses = Crash.addresses(in: line)
            // A crash loop repeats itself; a few explanations are enough.
            guard !addresses.isEmpty, decoded < 3 else { continue }
            decoded += 1
            let hash = lines[index...].lazy.compactMap(Crash.elfHash(in:)).first
                ?? lines.lazy.compactMap(Crash.elfHash(in:)).first
            result += Crash.decoded(addresses, hash: hash, buildFolder: record.buildFolder, idf: idf)
        }
        return result
    }

    /// Local time, as the app shows it.
    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func runToEnd(_ executable: URL, _ arguments: [String],
                                 _ heard: @escaping (String) -> Void) throws -> (status: Int32, output: [String]) {
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var output: [String] = []
        var status: Int32 = -1
        try CommandRun(executable: executable, arguments: arguments).start(onLine: { line in
            lock.lock()
            output.append(line)
            if output.count > 200 { output.removeFirst() }
            lock.unlock()
            heard(line)
        }, completion: {
            status = $0
            done.signal()
        })
        done.wait()
        return (status, output)
    }

    private static func waitUntilFree(_ port: String) throws {
        for _ in 0..<100 {
            // A port that a monitor holds exclusively refuses to open.
            let descriptor = open(port, O_RDWR | O_NOCTTY | O_NONBLOCK)
            if descriptor >= 0 {
                close(descriptor)
                return
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw FlashError("\(port) stays busy. Is idf.py monitor or another serial program using it?")
    }
}
