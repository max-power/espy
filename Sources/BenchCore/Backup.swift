import Foundation

/// A copy of one board's whole flash.
public struct Backup: Identifiable, Hashable {
    public let url: URL
    public let date: Date
    public let size: Int
    /// What the user called it; empty if nothing.
    public var name = ""
    public var id: URL { url }

    /// The name is kept in a small file beside the image, so that the image's own name and date stay.
    var nameFile: URL { url.deletingPathExtension().appendingPathExtension("name") }
}

/// Backups, one folder per board so that a restore cannot pick another board's image.
public struct BackupStore {
    public let root: URL

    public init(root: URL) { self.root = root }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ESP Bench/Backups")
    }

    public func folder(for boardID: String) -> URL {
        root.appendingPathComponent(boardID.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-"))
    }

    /// Finished backups, newest first.
    public func list(for boardID: String) -> [Backup] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(for: boardID), includingPropertiesForKeys: keys)) ?? []
        return files.compactMap { url -> Backup? in
            guard url.pathExtension == "bin",
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  let date = values.contentModificationDate,
                  let size = values.fileSize, Self.isWholeFlash(size) else { return nil }
            var backup = Backup(url: url, date: date, size: size)
            backup.name = (try? String(contentsOf: backup.nameFile, encoding: .utf8)) ?? ""
            return backup
        }
        .sorted { $0.url.lastPathComponent > $1.url.lastPathComponent }
    }

    public func rename(_ backup: Backup, to name: String) throws {
        if name.isEmpty {
            if FileManager.default.fileExists(atPath: backup.nameFile.path) {
                try FileManager.default.removeItem(at: backup.nameFile)
            }
        } else {
            try Data(name.utf8).write(to: backup.nameFile, options: .atomic)
        }
    }

    /// Moves a backup to the Trash, where it can still be fetched back.
    public func delete(_ backup: Backup, discard: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }) throws {
        try discard(backup.url)
        if FileManager.default.fileExists(atPath: backup.nameFile.path) { try discard(backup.nameFile) }
    }

    /// Where esptool should write. The file only counts as a backup after `finish`.
    public func newPartialFile(for boardID: String, at date: Date = Date()) throws -> URL {
        let folder = folder(for: boardID)
        // Backups hold whatever the board had stored, Wi-Fi passwords included.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return folder.appendingPathComponent(formatter.string(from: date) + ".bin.partial")
    }

    @discardableResult
    public func finish(_ partial: URL) throws -> URL {
        let manager = FileManager.default
        let size = (try manager.attributesOfItem(atPath: partial.path)[.size] as? Int) ?? 0
        guard Self.isWholeFlash(size) else {
            try? manager.removeItem(at: partial)
            throw FlashError("The backup is incomplete (\(size) bytes), so it was discarded.")
        }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: partial.path)
        let final = partial.deletingPathExtension()
        try manager.moveItem(at: partial, to: final)
        return final
    }

    /// Flash chips come in powers of two, here 1 MB to 128 MB.
    static func isWholeFlash(_ size: Int) -> Bool {
        size >= 1 << 20 && size <= 1 << 27 && size & (size - 1) == 0
    }
}

extension Esptool {
    /// The command that reads the whole flash. With Python at hand this is our own `read_flash.py`, which gets
    /// past a stall in `esptool read-flash` on built-in USB; a standalone esptool has to do it itself.
    public func backupCommand(port: String, baud: Int, to file: URL, script: URL?) -> [String] {
        if prefix.first == "-m", let script {
            return [script.path, port, String(baud), file.path]
        }
        return prefix + ["--port", port, "--baud", String(baud), "read-flash", "0", "ALL", file.path]
    }

    /// Flash mode, size and frequency are left as they are in the image.
    public static func restoreArguments(port: String, baud: Int, from file: URL) -> [String] {
        ["--port", port, "--baud", String(baud), "write-flash", "0x0", file.path]
    }

    /// Progress (0...1) of a single read or write.
    public static func progress(forLine line: String) -> Double? {
        guard let match = line.firstMatch(of: #/(?:Writing at|Reading from) 0x[0-9a-fA-F]+.*?([0-9]+(?:\.[0-9]+)?)%/#),
              let percent = Double(match.1) else { return nil }
        return percent / 100
    }
}
