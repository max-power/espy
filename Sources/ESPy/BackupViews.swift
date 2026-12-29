import ESPyCore
import SwiftUI

extension Backup {
    /// The icon on the Restore buttons. macOS 14 does not have the newer one.
    static var restoreSymbol: String {
        if #available(macOS 15.0, *) { "clock.arrow.trianglehead.counterclockwise.rotate.90" }
        else { "clock.arrow.circlepath" }
    }

    var summary: String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(self.size), countStyle: .memory)
        return "\(date.formatted(date: .abbreviated, time: .shortened)) · \(size)"
    }

    var title: String { name.isEmpty ? summary : "\(name) · \(summary)" }
}

extension View {
    /// Asks before a backup replaces what is on the board.
    func restoreDialog(_ pending: Binding<Backup?>, device: Device, model: AppModel, baud: Int,
                       then: @escaping () -> Void = {}) -> some View {
        confirmationDialog(
            "Restore \(model.name(device))?",
            isPresented: Binding(get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
            presenting: pending.wrappedValue
        ) { backup in
            Button("Restore", role: .destructive) {
                model.restore(backup, to: device, baud: baud)
                then()
            }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            var text = "\(device.mac.map { "MAC \($0)" } ?? device.kind) on \(device.shortPort). "
            text += "This replaces the whole flash, saved settings included, with the backup of \(backup.title)."
            if device.mac == nil {
                text += "\n\nThis board is remembered by its USB adapter, so check that it is the same board."
            }
            return Text(text)
        }
    }
}

/// The board's backups, and what can be done with them.
struct BackupView: View {
    @Environment(AppModel.self) private var model
    let device: Device
    @AppStorage("baud") private var baud = 460_800
    @State private var restoring: Backup?
    @State private var deleting: Backup?
    @State private var erasing = false

    /// Longer lists scroll inside the card.
    private static let shown = 3
    private static let rowHeight: CGFloat = 40

    var body: some View {
        let backups = model.backupList(device)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "externaldrive").font(.title3).foregroundStyle(.secondary)
                Text("Backups").font(.headline)
                if !backups.isEmpty {
                    Text(total(backups)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let newest = backups.first {
                    IconButton(title: "Show in Finder", systemImage: "folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([newest.url])
                    }
                }
                IconButton(title: "Erase the whole flash…", systemImage: "eraser", destructive: true) { erasing = true }
                    .disabled(model.isBusy(device))
            }
            Divider()
            if backups.isEmpty {
                Text("None yet. A backup saves the whole flash.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if backups.count <= Self.shown {
                list(backups)
            } else {
                // Half a row more than fits, to show that there is more.
                ScrollView { list(backups) }
                    .frame(height: (CGFloat(Self.shown) + 0.5) * Self.rowHeight)
            }
        }
        .card()
        .restoreDialog($restoring, device: device, model: model, baud: baud)
        .confirmationDialog(
            "Move this backup to the Trash?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { backup in
            Button("Move to Trash", role: .destructive) { model.delete(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text(backup.title + (backups.count == 1 ? "\n\nIt is the only backup of this board." : ""))
        }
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

    private func total(_ backups: [Backup]) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(backups.reduce(0) { $0 + $1.size }),
                                             countStyle: .memory)
        return "\(backups.count) · \(size)"
    }

    private func list(_ backups: [Backup]) -> some View {
        VStack(spacing: 0) {
            ForEach(backups) { backup in
                BackupRow(device: device, backup: backup,
                          restore: { restoring = backup }, delete: { deleting = backup })
                    .frame(height: Self.rowHeight)
            }
        }
    }
}

/// One backup: its name, what it holds, and buttons to write it back or throw it away.
private struct BackupRow: View {
    @Environment(AppModel.self) private var model
    let device: Device
    let backup: Backup
    let restore: () -> Void
    let delete: () -> Void
    @State private var firmware: Firmware?

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                TextField("Add a name", text: Binding(get: { backup.name }, set: { model.rename(backup, to: $0) }))
                    .textFieldStyle(.plain)
                    .font(.callout)
                Text(details)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(details)
            }
            Spacer(minLength: 0)
            IconButton(title: "Restore…", systemImage: Backup.restoreSymbol, action: restore)
                .disabled(model.isBusy(device))
            IconButton(title: "Move to Trash", systemImage: "trash", destructive: true, action: delete)
                .disabled(model.isBusy(device))
        }
        // Read once, not each time the row is drawn.
        .task(id: backup.url) { firmware = Firmware.inFlash(at: backup.url) }
    }

    private var details: String {
        (firmware.map { "\($0.project) \($0.version) · " } ?? "") + backup.summary
    }
}
