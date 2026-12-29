import BenchCore
import SwiftUI

struct DeviceView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @State private var renaming = false
    @State private var cardsHeight: CGFloat = 0
    @State private var dropping = false

    var body: some View {
        // The page scrolls when the window is too short; otherwise the monitor fills what the cards leave.
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 14) {
                        FlashView(device: device)
                        BackupView(device: device)
                        if let operation = model.operations[device.id] {
                            OperationView(operation: operation,
                                          cancel: { model.cancel(device) },
                                          close: { model.dismissOperation(device) })
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardsHeight = $0 }
                    MonitorView(device: device)
                        .frame(height: max(240, page.size.height - cardsHeight - 14 - 32))
                }
                .padding(16)
            }
        }
        .overlay { headerBackground }
        .dropDestination(for: URL.self) { urls, _ in model.drop(urls, on: device) } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        // The toolbar's own background starts a few points left of the sidebar divider.
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .navigation) { title }
            // Keeps the buttons at the right edge.
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.flexible)
            } else {
                ToolbarItem { Spacer() }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.identify(device) } label: {
                    Label("Identify", systemImage: "cpu").labelStyle(.titleAndIcon)
                }
                .help("Read the chip type and MAC. Restarts the board.")
                .disabled(model.isBusy(device))
                Button { model.restart(device) } label: {
                    Label("Restart", systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
                }
                .help("Restart the board")
                .disabled(model.isBusy(device))
            }
            // An empty item, so that the buttons end where the cards do.
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .primaryAction) { Color.clear.frame(width: 8, height: 1) }
                    .sharedBackgroundVisibility(.hidden)
            }
        }
    }

    /// An opaque strip behind the title bar, so that the page does not show through it when scrolled.
    /// It is as wide as this column, so it lines up with the sidebar divider.
    private var headerBackground: some View {
        GeometryReader { proxy in
            Color(nsColor: .windowBackgroundColor)
                .frame(height: proxy.safeAreaInsets.top)
                .overlay(alignment: .bottom) { Divider() }
                .offset(y: -proxy.safeAreaInsets.top)
        }
        .allowsHitTesting(false)
    }

    /// The board's name above its address. Plain text, so that it cannot shift when clicked;
    /// renaming happens in a popover.
    private var title: some View {
        let nickname = model.record(device).nickname
        return VStack(alignment: .leading, spacing: 0) {
            Button { renaming = true } label: {
                Text(nickname.isEmpty ? "Name this board" : nickname)
                    .font(.title3.bold())
                    .foregroundStyle(nickname.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Rename")
                .popover(isPresented: $renaming, arrowEdge: .bottom) {
                    TextField("Name this board", text: Binding(
                        get: { model.record(device).nickname },
                        set: { model.setNickname($0, for: device) }))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                        .padding(12)
                        .onSubmit { renaming = false }
                }
            Text([device.mac, device.shortPort].compactMap { $0 }.joined(separator: " · "))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .contextMenu {
                    if let mac = device.mac {
                        Button("Copy MAC Address") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(mac, forType: .string)
                        }
                    }
                }
        }
        .frame(width: 260, alignment: .leading)
        .padding(.leading, 12)
        .padding(.trailing, 6)
    }
}

struct FlashView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @AppStorage("baud") private var baud = 460_800
    @State private var pending: FlashPlan?
    @State private var pendingBuild: PendingBuild?

    /// What Build & Flash is about to do. The name is missing if the project was never built.
    private struct PendingBuild {
        let folder: String
        let project: String?
    }

    private var plan: Result<FlashPlan, Error>? {
        guard let folder = model.record(device).buildFolder else { return nil }
        return Result { try FlashPlan.load(from: URL(fileURLWithPath: folder)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "shippingbox.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 42, height: 42)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                details
            }
            Divider()
            // Two rows when the window is too narrow for one.
            ViewThatFits(in: .horizontal) {
                HStack {
                    chooseButton
                    Spacer()
                    baudPicker
                    actionButtons
                }
                VStack(alignment: .trailing) {
                    HStack {
                        chooseButton
                        Spacer()
                        baudPicker
                    }
                    HStack { actionButtons }
                }
            }
            .disabled(model.isBusy(device))
        }
        .card()
        .confirmationDialog(
            "Flash \(offered?.url.lastPathComponent ?? "") to \(model.name(device))?",
            isPresented: Binding(get: { offered != nil }, set: { if !$0 { model.offered = nil } }),
            presenting: offered
        ) { file in
            Button("Flash", role: .destructive) { model.flash(file, to: device, baud: baud) }
            Button("Cancel", role: .cancel) {}
        } message: { file in
            Text(confirmation(file))
        }
        .confirmationDialog(
            "Flash \(pending?.project ?? "") to \(model.name(device))?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { plan in
            Button("Flash", role: .destructive) { model.flash(plan, to: device, baud: baud) }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text(confirmation(plan))
        }
        .confirmationDialog(
            "Build and flash \(pendingBuild?.project ?? pendingBuild?.folder ?? "") to \(model.name(device))?",
            isPresented: Binding(get: { pendingBuild != nil }, set: { if !$0 { pendingBuild = nil } }),
            presenting: pendingBuild
        ) { build in
            Button("Build & Flash", role: .destructive) {
                model.buildAndFlash(device, expecting: build.project, baud: baud)
            }
            Button("Cancel", role: .cancel) {}
        } message: { build in
            Text(confirmation(build))
        }
    }

    private var chooseButton: some View {
        HStack {
            Button { model.chooseBuildFolder(for: device) } label: {
                Label("Choose Project…", systemImage: "folder")
            }
            .help("Or drop the project folder on this window")
            Button { model.chooseFirmwareFile(for: device) } label: {
                Label("Flash File…", systemImage: "doc.badge.arrow.up")
            }
            .help("Flash a downloaded full or merged .bin. Or drop it on this window.")
        }
        .fixedSize()
    }

    private var offered: FirmwareFile? {
        model.offered?.boardID == device.id ? model.offered?.file : nil
    }

    private func confirmation(_ file: FirmwareFile) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)
        let content = file.app.map { "\($0.project) \($0.version)" } ?? "firmware"
        var text = "\(target). The file holds \(content) for \(file.chip) (\(size)). It overwrites the flash from "
            + "the start, including settings stored in that range, often Wi-Fi and pairing."
        text += missingBackupNote
        if let previous = previousProject, let project = file.app?.project, previous != project {
            text += "\n\nWarning: this board last ran \(previous), not \(project)."
        }
        return text
    }

    private var baudPicker: some View {
        Picker("Baud", selection: $baud) {
            ForEach([115_200, 460_800, 921_600], id: \.self) { Text(String($0)).tag($0) }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button { model.build(device) } label: {
            Label("Build", systemImage: "hammer")
        }
        .fixedSize()
        .disabled(model.project(device) == nil)
        .help("Run idf.py build. Does not touch the board.")
        Button {
            // Read the build again, in case it changed since this view was drawn.
            if case .success(let fresh) = plan { pending = fresh }
        } label: {
            Label("Flash…", systemImage: "bolt")
        }
        .fixedSize()
        .disabled(!canFlash)
        .help("Flash the last build")
        Button {
            guard let project = model.project(device) else { return }
            var name: String?
            if case .success(let fresh) = plan { name = fresh.project }
            pendingBuild = PendingBuild(folder: project.folder.lastPathComponent, project: name)
        } label: {
            Label("Build & Flash…", systemImage: "bolt.fill")
        }
        .buttonStyle(.borderedProminent)
        .fixedSize()
        .disabled(model.project(device) == nil)
        .help("Build, then flash if the build succeeds")
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch plan {
            case nil:
                Text("No project chosen").font(.headline)
                Text("Choose an ESP-IDF project to build and flash it.")
                    .font(.caption).foregroundStyle(.secondary)
            case .failure(let error):
                Text(model.project(device)?.folder.lastPathComponent ?? "Project").font(.headline)
                Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            case .success(let plan):
                HStack {
                    Text(plan.project).font(.headline)
                    Text(plan.chip)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                Text(summary(plan)).font(.caption).foregroundStyle(.secondary)
                Text(plan.buildFolder.path).font(.caption).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(plan.buildFolder.path)
            }
            HStack(spacing: 2) {
                Label(onBoard, systemImage: "memorychip").font(.caption).foregroundStyle(.secondary)
                    .help(onBoardDetails)
                IconButton(title: "Read the firmware from the board. Restarts it.", systemImage: "arrow.clockwise") {
                    model.readFirmware(device, baud: baud)
                }
                .disabled(model.isBusy(device))
            }
        }
    }

    private var canFlash: Bool {
        if case .success = plan { return true }
        return false
    }

    private func summary(_ plan: FlashPlan) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(plan.totalSize), countStyle: .file)
        let built = plan.built.map { " · built \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
        return "\(plan.segments.count) files, \(size)\(built)"
    }

    private var onBoard: String {
        let record = model.record(device)
        if let erased = record.erased {
            return "On board: nothing, erased " + erased.formatted(date: .abbreviated, time: .shortened)
        }
        guard let firmware = record.firmware, let seen = record.firmwareSeen else { return "On board: not read yet" }
        return "On board: \(firmware.project) \(firmware.version) · seen "
            + seen.formatted(date: .abbreviated, time: .shortened)
    }

    private var onBoardDetails: String {
        guard let firmware = model.record(device).firmware else { return "" }
        return "Built \(firmware.built) with ESP-IDF \(firmware.idfVersion)"
    }

    /// The project the board ran when it was last seen.
    private var previousProject: String? {
        model.record(device).firmware?.project ?? model.record(device).lastFlashedProject
    }

    private func confirmation(_ plan: FlashPlan) -> String {
        var text = "\(target). This overwrites what is on the board."
        text += missingBackupNote
        if let previous = previousProject, previous != plan.project {
            text += "\n\nWarning: this board last ran \(previous), not \(plan.project)."
        }
        return text
    }

    private func confirmation(_ build: PendingBuild) -> String {
        var text = "\(target). If the build succeeds, it overwrites what is on the board."
        text += missingBackupNote
        if let previous = previousProject, previous != build.project {
            text += "\n\nWarning: this board last ran \(previous)"
            text += build.project.map { ", not \($0)." } ?? ". This project has not been built yet."
        }
        return text
    }

    private var target: String { "\(device.mac.map { "MAC \($0)" } ?? device.kind) on \(device.shortPort)" }

    private var missingBackupNote: String {
        model.backupList(device).isEmpty ? " There is no backup of it." : ""
    }
}

struct BackupView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @AppStorage("baud") private var baud = 460_800
    @State private var pending: Backup?
    @State private var managing = false
    @State private var erasing = false

    var body: some View {
        let backups = model.backupList(device)
        HStack(spacing: 10) {
            Image(systemName: "externaldrive")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Backups").font(.headline)
                Text(backups.first.map { "Latest: \($0.summary)" } ?? "None yet. A backup saves the whole flash.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !backups.isEmpty {
                Button { managing = true } label: {
                    Label("Manage…", systemImage: "list.bullet")
                }
                .help("Name, restore or delete backups")
            }
            Menu {
                ForEach(backups) { backup in
                    Button(backup.title) { pending = backup }
                }
            } label: {
                Label("Restore", systemImage: "arrow.counterclockwise")
            }
            .fixedSize()
            .disabled(backups.isEmpty || model.isBusy(device))
            Button { model.backUp(device, baud: baud) } label: {
                Label("Back Up", systemImage: "arrow.down.doc")
            }
            .disabled(model.isBusy(device))
            .help("Save the whole flash to a file. Restarts the board.")
            IconButton(title: "Erase the whole flash…", systemImage: "eraser") { erasing = true }
                .disabled(model.isBusy(device))
        }
        .card()
        .restoreDialog($pending, device: device, model: model, baud: baud)
        .sheet(isPresented: $managing) { BackupSheet(device: device) }
        .confirmationDialog("Erase everything on \(model.name(device))?", isPresented: $erasing) {
            Button("Back Up, Then Erase") { model.erase(device, backingUpFirst: true, baud: baud) }
            Button("Erase Without New Backup", role: .destructive) {
                model.erase(device, backingUpFirst: false, baud: baud)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(device.mac.map { "MAC \($0)" } ?? device.kind) on \(device.shortPort). Firmware, settings and "
                 + "pairing are all deleted.\n\n"
                 + (backups.first.map { "The latest backup is from \($0.summary)." } ?? "There is no backup of it."))
        }
    }
}

struct OperationView: View {
    let operation: Operation
    let cancel: () -> Void
    let close: () -> Void
    @State private var showOutput = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                switch operation.state {
                case .running:
                    Text(operation.title + "…").fontWeight(.medium)
                case .succeeded:
                    Label("\(operation.title): done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed:
                    Label("\(operation.title): failed", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                }
                Spacer()
                IconButton(title: "Copy output", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(operation.output.joined(separator: "\n"), forType: .string)
                }
                if operation.state == .running {
                    Button("Cancel", action: cancel)
                } else {
                    IconButton(title: "Close", systemImage: "xmark", action: close)
                }
            }
            if operation.state == .running {
                if let progress = operation.progress {
                    ProgressView(value: min(progress, 1))
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            Button { showOutput.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showOutput ? 90 : 0))
                    Text("OUTPUT").font(.caption.monospaced())
                }
                .padding(.vertical, 4)
                .padding(.trailing, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showOutput ? "Expanded" : "Collapsed")
            if showOutput {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(operation.output.enumerated()), id: \.offset) { _, line in
                            Text(line).textSelection(.enabled)
                        }
                    }
                    .font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .frame(height: 90)
            }
        }
        .card()
        // Open the output by itself when something went wrong or there is a result to read.
        .onChange(of: operation.state, initial: true) { _, state in
            if state == .failed || (state == .succeeded && operation.title == "Identifying") { showOutput = true }
        }
        .id(ObjectIdentifier(operation))
    }
}

struct MonitorView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @State private var input = ""
    @State private var follow = true
    @State private var filter = LogFilter()
    @FocusState private var searching: Bool

    var body: some View {
        let monitor = model.monitor(device)
        let wanted = monitor?.wanted == true
        let all = monitor?.log.lines ?? []
        let shown = filter.isActive ? all.filter(filter.matches) : all
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Label("Serial monitor", systemImage: "terminal").font(.headline)
                if monitor?.connected == true {
                    Circle().fill(.green).frame(width: 7, height: 7).help("Connected")
                }
                if let file = monitor?.recording {
                    Text("● Recording to \(file.lastPathComponent)")
                        .font(.caption).foregroundStyle(.red)
                        .lineLimit(1).truncationMode(.middle)
                        .help(file.path)
                }
                Spacer()
                IconButton(title: wanted ? "Stop monitor" : "Start monitor",
                           systemImage: wanted ? "stop.fill" : "play.fill") {
                    model.setMonitoring(!wanted, for: device)
                }
                IconButton(title: monitor?.recording.map { "Stop recording to \($0.lastPathComponent)" }
                           ?? "Record the log to a file…",
                           systemImage: monitor?.recording == nil ? "record.circle" : "stop.circle.fill",
                           active: monitor?.recording != nil) {
                    if monitor?.recording == nil {
                        model.chooseLogFile(for: device)
                    } else {
                        monitor?.stopRecording()
                    }
                }
                IconButton(title: "Follow new lines", systemImage: "arrow.down.to.line", active: follow) {
                    follow.toggle()
                }
                IconButton(title: filter.isActive ? "Copy shown lines" : "Copy log", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(filter.isActive ? shown.map(\.text).joined(separator: "\n")
                                                   : monitor?.log.text ?? "", forType: .string)
                }
                IconButton(title: "Clear log", systemImage: "trash") { monitor?.log.clear() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            filterBar(shown: shown.count, of: all.count)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(shown) { line in
                            Text(highlighted(line.text))
                                .foregroundStyle(line.text.hasPrefix(Crash.marker) ? Color.accentColor : color(line.level))
                                .textSelection(.enabled)
                        }
                        // An unfinished line cannot be filtered yet.
                        Text(filter.isActive ? "" : monitor?.log.partial ?? "").id("end")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .onChange(of: monitor?.log.added) {
                    if follow { proxy.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: filter) {
                    if follow { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                if monitor == nil || (!wanted && monitor?.log.text.isEmpty == true) {
                    Text("Press \(Image(systemName: "play.fill")) to read the board's serial output")
                        .font(.callout).foregroundStyle(.tertiary)
                } else if filter.isActive && shown.isEmpty {
                    Text("No matching lines").font(.callout).foregroundStyle(.tertiary)
                }
            }
            Divider()
            HStack {
                TextField("Send to the board", text: $input)
                    .textFieldStyle(.plain)
                    .onSubmit(send)
                IconButton(title: "Send", systemImage: "paperplane.fill", action: send)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .disabled(monitor?.connected != true)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
    }

    private func filterBar(shown: Int, of total: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search the log", text: $filter.search)
                .textFieldStyle(.plain)
                .focused($searching)
                .onExitCommand { filter.search = "" }
            if filter.isActive {
                Text("\(shown) of \(total)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize()
            }
            if !filter.search.isEmpty {
                IconButton(title: "Clear search", systemImage: "xmark.circle.fill") { filter.search = "" }
            }
            Picker("Show", selection: $filter.severity) {
                Text("All").tag(LogFilter.Severity.all)
                Text("Warnings").tag(LogFilter.Severity.warnings)
                Text("Errors").tag(LogFilter.Severity.errors)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Warnings includes errors")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        // Command-F puts the cursor in the search field.
        .background {
            Button("Find") { searching = true }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
        }
    }

    /// The line with every match of the search marked.
    private func highlighted(_ text: String) -> AttributedString {
        var result = AttributedString(text.isEmpty ? " " : text)
        guard !filter.search.isEmpty else { return result }
        var rest = result.startIndex..<result.endIndex
        while let found = result[rest].range(of: filter.search, options: .caseInsensitive) {
            result[found].backgroundColor = .yellow.opacity(0.4)
            rest = found.upperBound..<result.endIndex
        }
        return result
    }

    private func send() {
        model.monitor(device)?.port?.send(input + "\r\n")
        input = ""
    }

    private func color(_ level: Character?) -> Color {
        switch level {
        case "E": return .red
        case "W": return .orange
        default: return .primary
        }
    }
}
