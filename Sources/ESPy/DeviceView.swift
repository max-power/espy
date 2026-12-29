import ESPyCore
import SwiftUI

struct DeviceView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @State private var renaming = false
    @AppStorage("baud") private var baud = 460_800
    @State private var dropping = false
    @State private var operationHeight: CGFloat = 0
    @State private var listingBackups = false
    /// The backup picked from the header's list, and the one being asked about.
    @State private var picked: Backup?
    @State private var restoring: Backup?

    private func backupChoice(_ backups: [Backup]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(backups) { backup in
                    Button {
                        picked = backup
                        listingBackups = false
                    } label: {
                        Text(backup.title)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
        }
        .frame(width: 260)
        .frame(maxHeight: 260)
        // Ask only once the list has gone, or the question does not show.
        .onDisappear {
            restoring = picked
            picked = nil
        }
    }

    private var operationSpace: CGFloat {
        model.operations[device.id] == nil ? 0 : operationHeight
    }

    @ViewBuilder
    private var operationPanel: some View {
        if let operation = model.operations[device.id] {
            OperationView(operation: operation,
                          cancel: { model.cancel(device) },
                          close: { model.dismissOperation(device) })
                .frame(maxWidth: 520)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
                .padding(12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { operationHeight = $0 }
                // A new job starts with its output closed.
                .id(ObjectIdentifier(operation))
        }
    }

    var body: some View {
        // The cards scroll; the monitor sits below them and can be pulled up over them.
        GeometryReader { page in
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 14) {
                        BoardCard(device: device)
                        FlashView(device: device)
                        BackupView(device: device)
                    }
                    .padding(16)
                    // Room to scroll the last card out from under the progress panel.
                    .padding(.bottom, operationSpace)
                }
                // Progress floats here, above the monitor's bar, so that nothing on the page moves.
                .overlay(alignment: .bottom) { operationPanel }
                // The monitor leaves the panel its room when it is pulled all the way up.
                MonitorView(device: device, available: page.size.height - operationSpace)
            }
        }
        .restoreDialog($restoring, device: device, model: model, baud: baud)
        .dropDestination(for: URL.self) { urls, _ in model.drop(urls, on: device) } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { title }
            // Keeps the buttons at the right edge.
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.flexible)
            } else {
                ToolbarItem { Spacer() }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.restart(device) } label: {
                    Label("Restart", systemImage: "arrow.clockwise").labelStyle(UnderIconLabelStyle())
                }
                .help("Restart the board")
                .disabled(model.isBusy(device))
                Button { model.backUp(device, baud: baud) } label: {
                    Label("Back Up", systemImage: "arrow.down.doc").labelStyle(UnderIconLabelStyle())
                }
                .help("Save the whole flash to a file. Restarts the board.")
                .disabled(model.isBusy(device))
                let backups = model.backupList(device)
                // A button and a list, not a menu: macOS would not put a menu's name under its icon.
                Button { listingBackups = true } label: {
                    Label("Restore", systemImage: "arrow.counterclockwise").labelStyle(UnderIconLabelStyle())
                }
                .help(backups.isEmpty ? "There is no backup of this board yet" : "Write a backup back to the board")
                .disabled(model.isBusy(device) || backups.isEmpty)
                .popover(isPresented: $listingBackups, arrowEdge: .bottom) { backupChoice(backups) }
                Button { model.askToBuildAndFlash(device) } label: {
                    Label("Build & Flash…", systemImage: "bolt.fill").labelStyle(UnderIconLabelStyle())
                }
                .help(model.project(device) == nil ? "Choose a project first"
                      : "Build, then flash if the build succeeds")
                .disabled(model.isBusy(device) || model.project(device) == nil)
            }
            // An empty item, so that the buttons end where the cards do.
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .primaryAction) { Color.clear.frame(width: 8, height: 1) }
                    .sharedBackgroundVisibility(.hidden)
            }
        }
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
        .frame(width: 215, alignment: .leading)
        .padding(.leading, 12)
        .padding(.trailing, 6)
    }
}

struct FlashView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @AppStorage("baud") private var baud = 460_800
    @State private var pending: FlashPlan?

    private var pendingBuild: AppModel.PendingBuild? {
        model.pendingBuild?.boardID == device.id ? model.pendingBuild : nil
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
            isPresented: Binding(get: { pendingBuild != nil }, set: { if !$0 { model.pendingBuild = nil } }),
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
        // A set width: left to size itself, it shrinks to one digit in a narrow window.
        .frame(width: 130)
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

    private func confirmation(_ build: AppModel.PendingBuild) -> String {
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
                IconButton(title: showOutput ? "Hide output" : "Show output", systemImage: "eye",
                           active: showOutput) { showOutput.toggle() }
                    .accessibilityValue(showOutput ? "Expanded" : "Collapsed")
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
            if showOutput {
                // Edge to edge, across the card's own padding.
                Divider().padding(.horizontal, -14)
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
    }
}

struct MonitorView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    /// The height of the page, which is as far as the monitor can be pulled up.
    let available: CGFloat
    @AppStorage("monitorOpen") private var open = false
    @AppStorage("monitorHeight") private var chosenHeight = 320.0
    /// The height when a drag began.
    @State private var dragStart: CGFloat?

    static let barHeight: CGFloat = 38
    private static let smallest: CGFloat = 180

    private var height: CGFloat {
        open ? min(max(chosenHeight, Self.smallest), max(available, Self.smallest)) : Self.barHeight
    }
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
            Divider()
            bar(monitor, shown: shown, all: all)
            if open {
                Divider()
                content(monitor, wanted: wanted, shown: shown, total: all.count)
            }
        }
        .frame(height: height)
        .background(Color(nsColor: .controlBackgroundColor))
        // A flash starts the board afresh: show what it says.
        .onChange(of: model.record(device).lastFlashed) { _, flashed in
            guard flashed != nil else { return }
            open = true
            model.setMonitoring(true, for: device)
        }
        // Command-F opens the monitor and puts the cursor in the search field.
        .background {
            Button("Find") {
                open = true
                DispatchQueue.main.async { searching = true }
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
        }
    }

    private func bar(_ monitor: Monitor?, shown: [LogBuffer.Line], all: [LogBuffer.Line]) -> some View {
        let wanted = monitor?.wanted == true
        return HStack(spacing: 6) {
            IconButton(title: open ? "Close the monitor" : "Open the monitor",
                       systemImage: open ? "chevron.down" : "chevron.up") { open.toggle() }
            Label("Serial monitor", systemImage: "terminal").font(.headline).fixedSize()
            if monitor?.connected == true {
                Circle().fill(.green).frame(width: 7, height: 7).help("Connected")
            }
            if let file = monitor?.recording {
                Text("● Recording to \(file.lastPathComponent)")
                    .font(.caption).foregroundStyle(.red)
                    .lineLimit(1).truncationMode(.middle)
                    .help(file.path)
            }
            if open {
                Spacer()
            } else {
                // Closed, the bar still says what the board said last.
                let last = monitor?.log.partial.isEmpty == false ? monitor?.log.partial : all.last?.text
                Text(last ?? "")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 6)
                let errors = all.count { $0.level == "E" }
                if errors > 0 {
                    Text("\(errors) \(errors == 1 ? "error" : "errors")")
                        .font(.caption.monospacedDigit()).foregroundStyle(.red)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.red.opacity(0.12), in: Capsule())
                        .fixedSize()
                }
            }
            IconButton(title: wanted ? "Stop monitor" : "Start monitor",
                       systemImage: wanted ? "stop.fill" : "play.fill") {
                model.setMonitoring(!wanted, for: device)
            }
            if open {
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
        }
        .padding(.horizontal, 12)
        .frame(height: Self.barHeight - 1)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { open.toggle() }
        .gesture(resize)
        .onHover { inside in
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
    }

    /// Dragging the bar pulls the monitor up or pushes it down, and all the way down closes it.
    private var resize: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { drag in
                let start = dragStart ?? height
                dragStart = start
                let wanted = start - drag.translation.height
                if wanted < Self.smallest / 2 {
                    open = false
                    // Opens again as high as it was before this drag.
                    if start > Self.barHeight { chosenHeight = start }
                } else if wanted > Self.barHeight + 20 {
                    open = true
                    chosenHeight = min(max(wanted, Self.smallest), max(available, Self.smallest))
                }
            }
            .onEnded { _ in dragStart = nil }
    }

    private func content(_ monitor: Monitor?, wanted: Bool, shown: [LogBuffer.Line], total: Int) -> some View {
        VStack(spacing: 0) {
            filterBar(shown: shown.count, of: total)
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
                .onAppear {
                    if follow { proxy.scrollTo("end", anchor: .bottom) }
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
