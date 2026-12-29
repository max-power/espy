import BenchCore
import SwiftUI

extension Backup {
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

/// All backups of one board.
struct BackupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let device: Device
    @AppStorage("baud") private var baud = 460_800
    @State private var restoring: Backup?
    @State private var deleting: Backup?

    var body: some View {
        let backups = model.backupList(device)
        let total = ByteCountFormatter.string(fromByteCount: Int64(backups.reduce(0) { $0 + $1.size }),
                                              countStyle: .memory)
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Backups of \(model.name(device))").font(.headline)
                Spacer()
                Text("\(backups.count) · \(total)").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            Divider()
            if backups.isEmpty {
                ContentUnavailableView("No backups", systemImage: "externaldrive")
                    .frame(maxHeight: .infinity)
            } else {
                List(backups) { row($0) }
            }
            Divider()
            HStack {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        backups.first.map { [$0.url] } ?? [model.backups.root])
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 560, height: 380)
        .restoreDialog($restoring, device: device, model: model, baud: baud) { dismiss() }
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
    }

    private func row(_ backup: Backup) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Add a name", text: Binding(get: { backup.name }, set: { model.rename(backup, to: $0) }))
                    .textFieldStyle(.plain)
                    .fontWeight(.medium)
                let firmware = Firmware.inFlash(at: backup.url)
                Text(backup.summary + (firmware.map { " · \($0.project) \($0.version)" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Restore…") { restoring = backup }
                .disabled(model.isBusy(device))
            IconButton(title: "Move to Trash", systemImage: "trash") { deleting = backup }
                .disabled(model.isBusy(device))
        }
        .padding(.vertical, 3)
    }
}
