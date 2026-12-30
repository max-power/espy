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

/// What an agent's server is doing with a board, for the app to show. It is kept in a file beside the port's
/// lock, so it counts as running only while that lock is held.
public struct AgentActivity: Codable, Equatable {
    public enum State: String, Codable { case running, succeeded, failed }

    /// The same for every step of one job.
    public var id = UUID()
    public var title: String
    public var state = State.running
    public var progress: Double?
    public var output: [String] = []

    public init(title: String) { self.title = title }

    static func file(port: String, locks: URL) -> URL {
        locks.appendingPathComponent(port.replacingOccurrences(of: "/", with: "-") + ".json")
    }

    public static func read(port: String, folder: URL = AppFolder.url.appendingPathComponent("locks")) -> AgentActivity? {
        guard let data = try? Data(contentsOf: file(port: port, locks: folder)) else { return nil }
        return try? JSONDecoder().decode(AgentActivity.self, from: data)
    }
}

/// Keeps that file up to date while the server works. Lines arrive on background queues.
final class ActivityReporter {
    private var activity: AgentActivity
    private var progressOf: ((String) -> Double?)?
    private let file: URL
    private let lock = NSLock()
    private var written = Date.distantPast

    init(port: String, locks: URL, title: String) {
        activity = AgentActivity(title: title)
        file = AgentActivity.file(port: port, locks: locks)
        write(now: true)
    }

    /// The job moves on. `progress` reads how far it is from the lines that say so.
    func step(_ title: String, progress: ((String) -> Double?)? = nil) {
        lock.lock()
        defer { lock.unlock() }
        activity.title = title
        activity.progress = nil
        progressOf = progress
        write(now: true)
    }

    func line(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        if let value = progressOf?(line) {
            activity.progress = value
        } else {
            activity.output.append(line)
            if activity.output.count > 200 { activity.output.removeFirst() }
        }
        write(now: false)
    }

    /// Replaces the output, for a log that is shown as it stands.
    func show(_ lines: [String]) {
        lock.lock()
        defer { lock.unlock() }
        activity.output = lines
        write(now: false)
    }

    func finish(_ state: AgentActivity.State, _ message: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        activity.state = state
        if let message { activity.output += message.components(separatedBy: "\n") }
        write(now: true)
    }

    /// Only a few times a second: esptool and a chatty board print much faster than anyone reads.
    private func write(now: Bool) {
        guard now || Date().timeIntervalSince(written) > 0.2 else { return }
        written = Date()
        try? JSONEncoder().encode(activity).write(to: file, options: .atomic)
    }
}
