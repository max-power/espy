import Foundation

/// Where ESPY keeps board names and backups.
public enum AppFolder {
    public static var url: URL {
        // For tests of the agent server, so that they leave the real data alone.
        if let other = ProcessInfo.processInfo.environment["ESPY_DATA_DIR"] { return URL(fileURLWithPath: other) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ESPy")
    }
}

/// Held while working on a port, so that the app and the agent server take turns. It ends when the object
/// goes away, or the program does.
public final class PortClaim {
    private let descriptor: Int32

    /// Nil if someone else holds the port.
    public init?(port: String, folder: URL = AppFolder.url.appendingPathComponent("locks")) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = port.replacingOccurrences(of: "/", with: "-")
        descriptor = open(folder.appendingPathComponent(name).path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
    }

    deinit { close(descriptor) }
}
