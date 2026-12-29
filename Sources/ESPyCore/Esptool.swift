import Foundation

/// How to start esptool on this Mac.
public struct Esptool: Equatable {
    public let executable: URL
    public let prefix: [String]

    public init(executable: URL, prefix: [String] = []) {
        self.executable = executable
        self.prefix = prefix
    }

    /// Prefers the ESP-IDF installation selected in Espressif's installer, then a standalone esptool.
    public static func locate(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Esptool? {
        let manager = FileManager.default
        if let python = IDF.locate(home: home)?.python, manager.isExecutableFile(atPath: python) {
            return Esptool(executable: URL(fileURLWithPath: python), prefix: ["-m", "esptool"])
        }
        for path in ["/opt/homebrew/bin/esptool", "/usr/local/bin/esptool"] where manager.isExecutableFile(atPath: path) {
            return standalone(at: path)
        }
        return nil
    }

    /// Homebrew and pip install `esptool` as a Python script. Running that Python instead means our own reading
    /// script works with it too. A self-contained esptool is run as it is.
    static func standalone(at path: String) -> Esptool {
        if let file = FileHandle(forReadingAtPath: path) {
            defer { try? file.close() }
            if let start = try? file.read(upToCount: 1024),
               let line = String(decoding: start, as: UTF8.self).split(separator: "\n").first, line.hasPrefix("#!") {
                let python = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
                if URL(fileURLWithPath: python).lastPathComponent.hasPrefix("python"),
                   FileManager.default.isExecutableFile(atPath: python) {
                    return Esptool(executable: URL(fileURLWithPath: python), prefix: ["-m", "esptool"])
                }
            }
        }
        return Esptool(executable: URL(fileURLWithPath: path))
    }
}

/// Runs a command and hands over its output line by line. Carriage returns count as line ends.
public final class CommandRun {
    private let process = Process()

    public init(executable: URL, arguments: [String], environment extra: [String: String] = [:]) {
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONUNBUFFERED"] = "1"
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        process.environment = environment.merging(extra) { _, new in new }
    }

    /// Both closures are called on a background queue. `completion` gets the exit status.
    public func start(onLine: @escaping (String) -> Void, completion: @escaping (Int32) -> Void) throws {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        try process.run()

        DispatchQueue.global(qos: .userInitiated).async { [process] in
            var pending = Data()
            func emit() {
                let line = String(decoding: pending, as: UTF8.self)
                pending.removeAll(keepingCapacity: true)
                if !line.trimmingCharacters(in: .whitespaces).isEmpty { onLine(line) }
            }
            while case let chunk = pipe.fileHandleForReading.availableData, !chunk.isEmpty {
                for byte in chunk {
                    if byte == 0x0A || byte == 0x0D { emit() } else { pending.append(byte) }
                }
            }
            emit()
            process.waitUntilExit()
            completion(process.terminationStatus)
        }
    }

    /// Stops the command and everything it started: `Process` gives each command its own process group.
    public func cancel() {
        if process.isRunning { kill(-process.processIdentifier, SIGTERM) }
    }
}
