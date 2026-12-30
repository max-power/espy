import AppKit
import ESPyCore
import Observation
import UniformTypeIdentifiers

/// One build, flash or identify run for one board.
@Observable
final class Operation {
    enum State: Equatable { case running, succeeded, failed }

    var title: String
    var state = State.running
    var progress: Double?
    var output: [String] = []
    /// The user pressed Cancel, so nothing may follow, even if the command had just finished.
    @ObservationIgnored var cancelled = false
    /// A build does not touch the board, so the monitor can stay on.
    let usesPort: Bool
    /// The folder being built, if this is a build.
    let building: URL?
    /// Set if an agent is doing this. The app only watches, so it cannot cancel it.
    @ObservationIgnored private(set) var agentJob: UUID?
    var byAgent: Bool { agentJob != nil }
    @ObservationIgnored var run: CommandRun?
    /// Keeps the agent server off the port while this runs.
    @ObservationIgnored var claim: PortClaim?
    @ObservationIgnored private var incoming: [String] = []
    @ObservationIgnored private let lock = NSLock()

    init(title: String, building: URL? = nil, claim: PortClaim? = nil) {
        self.claim = claim
        self.title = title
        self.building = building
        usesPort = building == nil
    }

    init(watching activity: AgentActivity) {
        title = activity.title
        building = nil
        usesPort = true
        agentJob = activity.id
        show(activity)
    }

    /// Takes over what the agent's server says. Only what changed, so that the view rests in between.
    func show(_ activity: AgentActivity) {
        let now: State = switch activity.state {
        case .running: .running
        case .succeeded: .succeeded
        case .failed: .failed
        }
        if title != activity.title { title = activity.title }
        if progress != activity.progress { progress = activity.progress }
        if output != activity.output { output = activity.output }
        if state != now { state = now }
    }

    func receive(_ line: String, handle: @escaping (String) -> Void) {
        lock.lock()
        let schedule = incoming.isEmpty
        incoming.append(line)
        lock.unlock()
        // Batch updates: a build prints thousands of lines.
        if schedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.drain(handle) }
        }
    }

    func drain(_ handle: (String) -> Void) {
        lock.lock()
        let lines = incoming
        incoming.removeAll()
        lock.unlock()
        lines.forEach(handle)
        if output.count > 2000 { output.removeFirst(output.count - 2000) }
    }
}

/// The serial monitor of one board.
@Observable
final class Monitor {
    var log = LogBuffer()
    /// The user wants the monitor on; it reconnects after flashing or replugging.
    var wanted = false
    var connected = false
    /// The file the log is being written to, if it is.
    private(set) var recording: URL?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var recorder: LogRecorder?
    @ObservationIgnored var port: SerialPort?
    @ObservationIgnored private var incoming = Data()
    @ObservationIgnored private let lock = NSLock()

    func receive(_ data: Data) {
        lock.lock()
        let schedule = incoming.isEmpty
        incoming.append(data)
        lock.unlock()
        // Batch updates so a chatty board does not swamp the interface.
        if schedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.drain() }
        }
    }

    /// Called for each line of a crash report that holds code addresses.
    @ObservationIgnored var onCrash: ((LogBuffer.Line, [String]) -> Void)?

    func drain() {
        lock.lock()
        let data = incoming
        incoming.removeAll()
        lock.unlock()
        if data.isEmpty { return }
        let before = log.added
        log.append(data)
        defer {
            if let failure = recorder?.failure {
                stopRecording()
                log.note("recording stopped: \(failure.localizedDescription)")
            }
        }
        for line in log.lines.suffix(log.added - before) {
            let addresses = Crash.addresses(in: line.text)
            if !addresses.isEmpty { onCrash?(line, addresses) }
        }
    }

    func record(to url: URL) throws {
        stopRecording()
        let recorder = try LogRecorder(url: url, existing: log.lines.map(\.text))
        log.onLine = { recorder.write($0) }
        self.recorder = recorder
        recording = url
        // Without this the Mac would doze off, and App Nap would slow the reading down.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Recording a serial log")
    }

    func stopRecording() {
        if !log.partial.isEmpty { log.onLine?(log.partial) }
        log.onLine = nil
        recorder = nil
        recording = nil
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
    }

    func disconnect(_ reason: String) {
        guard let port else { return }
        port.close()
        self.port = nil
        connected = false
        drain()
        log.note(reason)
    }
}

@Observable
final class AppModel {
    private(set) var devices: [Device] = []
    var selection: String?
    private(set) var store = BoardStore(url: BoardStore.defaultURL)
    private(set) var operations: [String: Operation] = [:]
    private(set) var monitors: [String: Monitor] = [:]
    let esptool = Esptool.locate()
    let idf = IDF.locate()
    let backups = BackupStore(root: BackupStore.defaultRoot)
    /// Bumped when a backup appears, so that views read the folder again.
    private var backupRevision = 0
    var errorMessage: String?
    /// A downloaded firmware waiting for the user's yes.
    var offered: (boardID: String, file: FirmwareFile)?

    /// What Build & Flash is about to do, while it asks. The name is missing if the project was never built.
    struct PendingBuild {
        let boardID: String
        let folder: String
        let project: String?
    }

    var pendingBuild: PendingBuild?

    func askToBuildAndFlash(_ device: Device) {
        guard let project = project(device) else { return }
        let plan = try? FlashPlan.load(from: project.folder)
        pendingBuild = PendingBuild(boardID: device.id, folder: project.folder.lastPathComponent, project: plan?.project)
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var agentTimer: Timer?
    @ObservationIgnored private let notifier = Notifier()

    init() {
        notifier.onOpen = { [weak self] id in
            if self?.devices.contains(where: { $0.id == id }) == true { self?.selection = id }
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        // More often than that, so that an agent's progress moves smoothly.
        agentTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.followAgents() }
    }

    var selectedDevice: Device? { devices.first { $0.id == selection } }

    func refresh() {
        // The agent server may have flashed or backed up a board.
        if store.isStale { store.reload() }
        var found = DeviceScanner.scan()
        #if DEBUG
        // For trying the interface without hardware: ESPY_FAKE_PORT=/dev/ttys012
        if let port = ProcessInfo.processInfo.environment["ESPY_FAKE_PORT"] {
            found.append(Device(port: port, vendorID: Device.espressifVendorID, productID: 0x1001,
                                usbSerial: "00:00:00:00:00:00", productName: "Fake board"))
        }
        #endif
        if found != devices {
            devices = found
            found.forEach(recallFirmware)
            found.forEach(recallFlashSize)
        }
        if selectedDevice == nil, let first = devices.first { selection = first.id }
        followAgents()

        for (id, monitor) in monitors where monitor.wanted {
            let device = devices.first { $0.id == id }
            if monitor.connected, device == nil {
                monitor.disconnect("unplugged")
            } else if let device, !isUsingPort(device) {
                // The monitor steps aside while an agent works on the board.
                let free = PortClaim(port: device.port) != nil
                if monitor.connected, !free {
                    monitor.disconnect("paused: an agent is using the board")
                } else if !monitor.connected, free {
                    connect(monitor, to: device, quietly: true)
                }
            }
        }
    }

    /// Mirrors what an agent does with a board in that board's progress card. While it runs, the board counts
    /// as busy, which grays out everything that would get in its way.
    private func followAgents() {
        for device in devices {
            let current = operations[device.id]
            // Our own job holds the port, so no agent can be at work.
            if let current, current.state == .running, !current.byAgent { continue }
            guard var activity = AgentActivity.read(port: device.port) else { continue }
            // A server that was stopped halfway leaves its file saying "running", with the port free.
            if activity.state == .running, PortClaim(port: device.port) != nil {
                activity = AgentActivity.read(port: device.port) ?? activity
                if activity.state == .running {
                    activity.state = .failed
                    activity.output.append("The agent's server stopped before it finished.")
                }
            }
            if let current, current.agentJob == activity.id {
                if current.state == .running { current.show(activity) }
            } else if activity.state == .running {
                // A new job. One that ended before we saw it is left alone, as is a card that was closed.
                operations[device.id] = Operation(watching: activity)
            }
        }
        // An unplugged board takes its job with it.
        for (id, operation) in operations where operation.byAgent && !devices.contains(where: { $0.id == id }) {
            operations[id] = nil
        }
    }

    // MARK: Boards

    func record(_ device: Device) -> BoardRecord { store[device.id] }

    func name(_ device: Device) -> String { record(device).name(for: device) }

    func setNickname(_ nickname: String, for device: Device) {
        var record = record(device)
        record.nickname = nickname
        store[device.id] = record
    }

    func chooseBuildFolder(for device: Device) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose an ESP-IDF project folder (or its build folder)"
        panel.prompt = "Use"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        useProject(url, for: device)
    }

    private func useProject(_ url: URL, for device: Device) {
        // A project that has not been built yet is fine; the Build button takes care of it.
        do {
            if Project(url) == nil { _ = try FlashPlan.load(from: url) }
            var record = record(device)
            record.buildFolder = url.path
            store[device.id] = record
        } catch {
            errorMessage = "\(url.lastPathComponent) is not an ESP-IDF project or build folder."
        }
    }

    func chooseFirmwareFile(for device: Device) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.message = "Choose a full firmware image (.bin), such as a downloaded release"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        offer(url, to: device)
    }

    private func offer(_ url: URL, to device: Device) {
        do {
            offered = (device.id, try FirmwareFile(url))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A project folder or a .bin dropped on a board's page.
    func drop(_ urls: [URL], on device: Device) -> Bool {
        guard urls.count == 1, let url = urls.first, url.isFileURL else {
            errorMessage = "Drop one project folder or one .bin file."
            return false
        }
        // A picture does not touch the board, so it is welcome while the board is busy.
        if BoardCard.showsPicture, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            setPhoto(url, for: device)
            return true
        }
        guard !device.isRaspberryPi else {
            errorMessage = "This is not an ESP32, so there is nothing to flash it with."
            return false
        }
        guard !isBusy(device) else {
            errorMessage = "Wait until the board is done."
            return false
        }
        if url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            useProject(url, for: device)
        } else if url.pathExtension.lowercased() == "bin" {
            offer(url, to: device)
        } else {
            errorMessage = "Drop a project folder or a .bin file."
        }
        return true
    }

    // MARK: Firmware

    private func setFirmware(_ firmware: Firmware?, seen: Date = Date(), for device: Device) {
        var record = record(device)
        record.firmware = firmware
        record.firmwareSeen = firmware == nil ? nil : seen
        record.erased = nil
        store[device.id] = record
    }

    /// For a board not read yet, its newest backup says what it ran then, without restarting it.
    private func recallFirmware(_ device: Device) {
        let record = record(device)
        guard record.firmware == nil, let backup = backups.list(for: device.id).first,
              record.lastFlashed.map({ $0 < backup.date }) ?? true,
              let firmware = Firmware.inFlash(at: backup.url) else { return }
        setFirmware(firmware, seen: backup.date, for: device)
    }

    /// A backup of the whole flash also says how large the flash is.
    private func recallFlashSize(_ device: Device) {
        var record = record(device)
        guard record.hardware?.flash == nil, let backup = backups.list(for: device.id).first,
              let bytes = (try? backup.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              let size = Hardware.flashSize(ofBackup: bytes) else { return }
        var hardware = record.hardware ?? Hardware()
        hardware.flash = size
        record.hardware = hardware
        store[device.id] = record
    }

    // MARK: Picture

    private let photos = BoardPhotos()
    /// Bumped when a photo changes, so that views load it again.
    private var photoRevision = 0

    func photo(_ device: Device) -> NSImage? {
        _ = photoRevision
        return photos.photo(for: device.id).flatMap { NSImage(contentsOf: $0) }
    }

    func setShape(_ shape: BoardShape, for device: Device) {
        removePhoto(for: device)
        var record = record(device)
        record.shape = shape
        store[device.id] = record
    }

    func choosePhoto(for device: Device) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a picture of this board"
        if panel.runModal() == .OK, let url = panel.url { setPhoto(url, for: device) }
    }

    func setPhoto(_ url: URL, for device: Device) {
        guard NSImage(contentsOf: url) != nil else {
            errorMessage = "\(url.lastPathComponent) is not a picture ESPY can show."
            return
        }
        do {
            try photos.set(url, for: device.id)
        } catch {
            errorMessage = error.localizedDescription
        }
        photoRevision += 1
    }

    func removePhoto(for device: Device) {
        do {
            try photos.remove(for: device.id)
        } catch {
            errorMessage = error.localizedDescription
        }
        photoRevision += 1
    }

    /// Reads which app the board runs. This restarts the board.
    func readFirmware(_ device: Device, baud: Int) {
        guard let script = Bundle.main.url(forResource: "read_flash", withExtension: "py"),
              esptool?.prefix.first == "-m" else {
            errorMessage = "Reading the firmware needs esptool from ESP-IDF or Homebrew."
            return
        }
        let parts = FileManager.default.temporaryDirectory.appendingPathComponent("firmware-\(UUID().uuidString).bin")
        runEsptool(on: device, title: "Reading firmware",
                   command: { _ in [script.path, device.port, String(baud), parts.path, "--firmware"] },
                   onFinish: { [weak self] succeeded in
            defer { try? FileManager.default.removeItem(at: parts) }
            guard let self, succeeded else { return }
            let firmware = Firmware.inFlash(at: parts)
            self.setFirmware(firmware, for: device)
            if firmware == nil { throw FlashError("No ESP-IDF app was found on this board.") }
        })
    }

    // MARK: Monitor

    func monitor(_ device: Device) -> Monitor? { monitors[device.id] }

    func setMonitoring(_ on: Bool, for device: Device) {
        let monitor = monitors[device.id] ?? Monitor()
        monitors[device.id] = monitor
        monitor.onCrash = { [weak self, weak monitor] line, addresses in
            // The crash report goes on for a moment, and names the program's hash after the addresses.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                if let self, let monitor { self.decode(addresses, at: line.id, in: monitor, boardID: device.id) }
            }
        }
        monitor.wanted = on
        if !on {
            monitor.disconnect("stopped")
        } else if !isUsingPort(device) {
            connect(monitor, to: device, quietly: false)
        }
    }

    private func connect(_ monitor: Monitor, to device: Device, quietly: Bool) {
        guard !monitor.connected else { return }
        // Not while an agent works on the board, or its flash would lose bytes to us. The next refresh tries again.
        guard PortClaim(port: device.port) != nil else {
            if !quietly { monitor.log.note("waiting: an agent is using the board") }
            return
        }
        do {
            monitor.port = try SerialPort(
                path: device.port,
                onData: { [weak monitor] in monitor?.receive($0) },
                onDisconnect: { [weak monitor] in
                    DispatchQueue.main.async { monitor?.disconnect("disconnected") }
                })
            monitor.connected = true
            monitor.log.note("connected to \(device.shortPort)")
        } catch {
            // While reconnecting, the port may not be ready yet; the next refresh tries again.
            if !quietly {
                monitor.wanted = false
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: Crash decoding

    /// Adds file and line numbers under a crash, if the board's project was built into what is running.
    private func decode(_ addresses: [String], at id: Int, in monitor: Monitor, boardID: String) {
        // Prefer the hash that ends this report; the one from booting will do.
        let hashes = monitor.log.lines.compactMap { line in Crash.elfHash(in: line.text).map { (line.id, $0) } }
        let hash = (hashes.first { $0.0 > id } ?? hashes.last)?.1
        let folder = store[boardID].buildFolder
        let idf = idf

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Crash.decoded(addresses, hash: hash, buildFolder: folder, idf: idf)
            DispatchQueue.main.async { monitor.log.insert(result, after: id) }
        }
    }

    // MARK: Build

    func project(_ device: Device) -> Project? {
        record(device).buildFolder.flatMap { Project(URL(fileURLWithPath: $0)) }
    }

    /// Builds the device's project and, only if that succeeds, flashes the result.
    /// `expecting` is the project name the user confirmed, when it was known before the build.
    func buildAndFlash(_ device: Device, expecting: String?, baud: Int) {
        build(device, title: "Build & Flash: building") { [weak self] folder in
            guard let self else { return }
            let built = self.operations[device.id]
            defer {
                if self.operations[device.id] === built {
                    self.notifier.post(Notice(title: "Built, but not flashed", body: self.name(device)),
                                       boardID: device.id)
                }
            }
            do {
                let plan = try FlashPlan.load(from: folder)
                if let expecting, plan.project != expecting {
                    self.errorMessage = "The build made \(plan.project), not \(expecting), so nothing was flashed. "
                        + "Check the project, then press Flash."
                    return
                }
                self.flash(plan, to: device, baud: baud)
            } catch {
                self.errorMessage = "Built, but not flashed: \(error.localizedDescription)"
            }
        }
    }

    func build(_ device: Device, title: String = "Building", then: ((URL) -> Void)? = nil) {
        guard let idf else {
            errorMessage = "ESP-IDF was not found. Install it with Espressif's installation manager (eim)."
            return
        }
        guard let project = project(device), !isBusy(device) else { return }
        guard !isBuilding(project.buildFolder) else {
            errorMessage = "This project is already being built."
            return
        }
        do {
            var counter = BuildProgress()
            start(try idf.buildCommand(for: project),
                  Operation(title: "\(title) \(project.folder.lastPathComponent)", building: project.buildFolder),
                  on: device, job: .build(project.folder.lastPathComponent), then: then.map { next in { next(project.buildFolder) } }) { operation, line in
                if let value = counter.progress(forLine: line) { operation.progress = value }
                operation.output.append(line)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func isBuilding(_ folder: URL) -> Bool {
        operations.values.contains { $0.state == .running && $0.building?.standardizedFileURL == folder.standardizedFileURL }
    }

    // MARK: esptool

    func isBusy(_ device: Device) -> Bool { operations[device.id]?.state == .running }

    /// Whether our own job has the port. An agent's job is seen through the port's lock instead.
    private func isUsingPort(_ device: Device) -> Bool {
        guard let operation = operations[device.id] else { return false }
        return operation.state == .running && operation.usesPort && !operation.byAgent
    }

    func flash(_ plan: FlashPlan, to device: Device, baud: Int) {
        guard !isBuilding(plan.buildFolder) else {
            errorMessage = "This project is being built. Flash it when the build is done."
            return
        }
        runEsptool(on: device, title: "Flashing \(plan.project)", job: .flash(plan.project),
                   arguments: plan.esptoolArguments(port: device.port, baud: baud),
                   progress: plan.progress(forLine:)) { [weak self] succeeded in
            guard let self, succeeded else { return }
            var record = self.record(device)
            record.lastFlashedProject = plan.project
            record.lastFlashed = Date()
            self.store[device.id] = record
            self.setFirmware(plan.segments.lazy.compactMap { Firmware.ofImage(at: $0.file) }.first, for: device)
        }
    }

    func flash(_ file: FirmwareFile, to device: Device, baud: Int) {
        // The file may have changed or gone since it was offered.
        guard let file = try? FirmwareFile(file.url) else {
            errorMessage = "\(file.url.lastPathComponent) changed or is gone. Nothing was done."
            return
        }
        let name = file.url.lastPathComponent
        runEsptool(on: device, title: "Flashing \(name)", job: .flash(name),
                   arguments: file.esptoolArguments(port: device.port, baud: baud),
                   progress: Esptool.progress(forLine:)) { [weak self] succeeded in
            guard let self, succeeded else { return }
            var record = self.record(device)
            record.lastFlashedProject = file.app?.project
            record.lastFlashed = Date()
            self.store[device.id] = record
            self.setFirmware(file.app, for: device)
        }
    }

    // MARK: Erase

    /// Deletes everything on the board, after saving it first if asked. No backup, no erase.
    func erase(_ device: Device, backingUpFirst: Bool, baud: Int) {
        if backingUpFirst {
            backUp(device, baud: baud) { [weak self] in
                self?.erase(device, backingUpFirst: false, baud: baud)
            }
            return
        }
        runEsptool(on: device, title: "Erasing", job: .erase,
                   arguments: ["--port", device.port, "erase-flash"],
                   onFinish: { [weak self] succeeded in
            guard let self, succeeded else { return }
            var record = self.record(device)
            record.lastFlashedProject = nil
            // Also keeps an older backup from being taken for what is on the board.
            record.lastFlashed = Date()
            record.firmware = nil
            record.firmwareSeen = nil
            record.erased = Date()
            self.store[device.id] = record
        })
    }

    // MARK: Log recording

    func chooseLogFile(for device: Device) {
        let panel = NSSavePanel()
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "\(name(device)) \(day).log".replacing(#/[\/:]/#, with: "-")
        panel.message = "The log is saved here and keeps being written until you stop recording."
        panel.prompt = "Record"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if monitor(device)?.wanted != true { setMonitoring(true, for: device) }
        do {
            try monitors[device.id]?.record(to: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Backup

    func backupList(_ device: Device) -> [Backup] {
        _ = backupRevision
        return backups.list(for: device.id)
    }

    func rename(_ backup: Backup, to name: String) {
        do {
            try backups.rename(backup, to: name)
        } catch {
            errorMessage = error.localizedDescription
        }
        backupRevision += 1
    }

    func delete(_ backup: Backup) {
        do {
            try backups.delete(backup)
        } catch {
            errorMessage = error.localizedDescription
        }
        backupRevision += 1
    }

    func backUp(_ device: Device, baud: Int, then: (() -> Void)? = nil) {
        let partial: URL
        do {
            partial = try backups.newPartialFile(for: device.id)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let script = Bundle.main.url(forResource: "read_flash", withExtension: "py")
        runEsptool(on: device, title: "Backing up", job: .backUp, then: then,
                   command: { $0.backupCommand(port: device.port, baud: baud, to: partial, script: script) },
                   progress: Esptool.progress(forLine:)) { [weak self] succeeded in
            guard let self else { return }
            defer { self.backupRevision += 1 }
            if succeeded {
                let firmware = Firmware.inFlash(at: partial)
                try self.backups.finish(partial)
                self.setFirmware(firmware, for: device)
            } else {
                try? FileManager.default.removeItem(at: partial)
            }
        }
    }

    func restore(_ backup: Backup, to device: Device, baud: Int) {
        // Only this board's backups, and only if the file is still there in full.
        guard backupList(device).contains(where: { $0.url == backup.url }) else {
            errorMessage = "That backup is no longer there."
            return
        }
        runEsptool(on: device, title: "Restoring", job: .restore,
                   arguments: Esptool.restoreArguments(port: device.port, baud: baud, from: backup.url),
                   progress: Esptool.progress(forLine:)) { [weak self] succeeded in
            guard let self, succeeded else { return }
            var record = self.record(device)
            record.lastFlashedProject = nil
            record.lastFlashed = nil
            self.store[device.id] = record
            self.setFirmware(Firmware.inFlash(at: backup.url), for: device)
        }
    }

    /// Asks the chip for its MAC and type. This restarts the board.
    /// Reads the chip and, when esptool's Python is at hand, the firmware too. Restarts the board.
    func identify(_ device: Device, baud: Int) {
        if Bundle.main.url(forResource: "read_flash", withExtension: "py") != nil, esptool?.prefix.first == "-m" {
            readFirmware(device, baud: baud)
            return
        }
        runEsptool(on: device, title: "Identifying",
                   arguments: ["--port", device.port, "flash-id"])
    }

    func restart(_ device: Device) {
        runEsptool(on: device, title: "Restarting",
                   arguments: ["--port", device.port, "run"])
    }

    func cancel(_ device: Device) {
        operations[device.id]?.cancelled = true
        operations[device.id]?.run?.cancel()
    }

    func dismissOperation(_ device: Device) {
        if !isBusy(device) { operations[device.id] = nil }
    }

    private func runEsptool(on device: Device, title: String, job: Job? = nil,
                            then: (() -> Void)? = nil, arguments: [String] = [],
                            command: ((Esptool) -> [String])? = nil,
                            progress: ((String) -> Double?)? = nil,
                            onFinish: ((Bool) throws -> Void)? = nil) {
        guard let esptool else {
            errorMessage = "esptool was not found. Install ESP-IDF, or run: brew install esptool"
            return
        }
        guard !device.isRaspberryPi, !isBusy(device) else { return }
        guard let claim = PortClaim(port: device.port) else {
            errorMessage = "An agent is using this board. Try again when it is done."
            return
        }
        // The port must still belong to the board the user picked.
        guard DeviceScanner.scan().contains(where: { $0.port == device.port && $0.id == device.id })
                || isFake(device) else {
            errorMessage = "The board on \(device.shortPort) changed. Nothing was done."
            refresh()
            return
        }
        monitors[device.id]?.disconnect("paused: \(title.lowercased())")
        start(CommandRun(executable: esptool.executable,
                         arguments: command?(esptool) ?? esptool.prefix + arguments),
              Operation(title: title, claim: claim), on: device, job: job, onFinish: onFinish, then: then) { operation, line in
            if let value = progress?(line) {
                operation.progress = value
            } else {
                operation.output.append(line)
                self.note(line, about: device)
            }
        }
    }

    /// Keeps what esptool mentions about the hardware in passing.
    private func note(_ line: String, about device: Device) {
        var record = record(device)
        var hardware = record.hardware ?? Hardware()
        guard hardware.read(line) else { return }
        record.hardware = hardware
        store[device.id] = record
    }

    private func start(_ run: CommandRun, _ operation: Operation, on device: Device, job: Job? = nil,
                       onFinish: ((Bool) throws -> Void)? = nil,
                       then: (() -> Void)? = nil,
                       handle: @escaping (Operation, String) -> Void) {
        operations[device.id] = operation
        operation.run = run
        if job != nil { notifier.requestPermission() }
        // Weak, because the operation holds the run, which holds these closures while it works.
        let deliver: (String) -> Void = { [weak operation] line in
            if let operation { handle(operation, line) }
        }
        do {
            try run.start(
                onLine: { operation.receive($0, handle: deliver) },
                completion: { [weak self] status in
                    DispatchQueue.main.async {
                        operation.drain(deliver)
                        var succeeded = status == 0
                        do {
                            try onFinish?(succeeded)
                        } catch {
                            succeeded = false
                            operation.output.append(error.localizedDescription)
                        }
                        operation.state = succeeded ? .succeeded : .failed
                        operation.claim = nil
                        self?.refresh()
                        if let self, let job,
                           let notice = Notice.finished(job, board: self.name(device), succeeded: succeeded,
                                                        cancelled: operation.cancelled, flashFollows: then != nil && operation.building != nil) {
                            self.notifier.post(notice, boardID: device.id)
                        }
                        if succeeded, !operation.cancelled { then?() }
                    }
                })
        } catch {
            operation.state = .failed
            operation.claim = nil
            operation.output.append(error.localizedDescription)
        }
    }

    private func isFake(_ device: Device) -> Bool {
        #if DEBUG
        return device.port == ProcessInfo.processInfo.environment["ESPY_FAKE_PORT"]
        #else
        return false
        #endif
    }
}
