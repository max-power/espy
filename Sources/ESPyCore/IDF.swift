import Foundation

/// The ESP-IDF installation selected in Espressif's installer.
public struct IDF: Equatable {
    public let python: String
    public let path: String
    public let activationScript: String

    public static func locate(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> IDF? {
        struct Installations: Decodable {
            struct Installation: Decodable {
                let id: String
                let python: String
                let path: String
                let activationScript: String
            }
            let idfInstalled: [Installation]
            let idfSelectedId: String?
        }
        let url = home.appendingPathComponent(".espressif/tools/eim_idf.json")
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode(Installations.self, from: data),
              let found = list.idfInstalled.first(where: { $0.id == list.idfSelectedId }) ?? list.idfInstalled.first
        else { return nil }
        return IDF(python: found.python, path: found.path, activationScript: found.activationScript)
    }

    /// Turns what `activate_idf.sh -e` prints into variables for a child process.
    static func environment(fromActivationOutput output: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in output.split(separator: "\n") {
            guard let equals = line.firstIndex(of: "=") else { continue }
            result[String(line[..<equals])] = String(line[line.index(after: equals)...])
        }
        // The tools come first; the system path holds what the installer relies on, such as Homebrew's cmake.
        if let tools = result["PATH"], let system = result.removeValue(forKey: "SYSTEM_PATH") {
            result["PATH"] = tools + ":" + system
        }
        return result
    }

    public func environment() throws -> [String: String] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [activationScript, "-e"]
        process.standardOutput = pipe
        // The agent server's own input carries its protocol; children must not read it.
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let result = Self.environment(fromActivationOutput: output)
        guard process.terminationStatus == 0, result["PATH"] != nil else {
            throw FlashError("Could not read the ESP-IDF environment from \(activationScript).")
        }
        return result
    }

    /// Runs one of the toolchain's programs and returns what it prints.
    public func run(_ tool: String, _ arguments: [String]) throws -> String {
        let environment = try environment()
        let folders = (environment["PATH"] ?? "").split(separator: ":")
        guard let found = folders.map({ "\($0)/\(tool)" }).first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw FlashError("\(tool) is not in the ESP-IDF tools.")
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: found)
        process.arguments = arguments
        process.standardOutput = pipe
        // The agent server's own input carries its protocol; children must not read it.
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw FlashError("\(tool) failed.") }
        return output
    }

    public func buildCommand(for project: Project) throws -> CommandRun {
        CommandRun(executable: URL(fileURLWithPath: python),
                   arguments: [path + "/tools/idf.py", "-C", project.folder.path, "-B", project.buildFolder.path, "build"],
                   environment: try environment())
    }
}

/// An ESP-IDF project, built or not.
public struct Project: Equatable {
    public let folder: URL
    public let buildFolder: URL

    /// Accepts the project folder or its build folder.
    public init?(_ chosen: URL) {
        let manager = FileManager.default
        func has(_ name: String, in url: URL) -> Bool {
            manager.fileExists(atPath: url.appendingPathComponent(name).path)
        }
        if has("CMakeCache.txt", in: chosen) || has("project_description.json", in: chosen) {
            struct Description: Decodable { let project_path: String? }
            let recorded = (try? Data(contentsOf: chosen.appendingPathComponent("project_description.json")))
                .flatMap { try? JSONDecoder().decode(Description.self, from: $0) }?.project_path
            folder = recorded.map { URL(fileURLWithPath: $0) } ?? chosen.deletingLastPathComponent()
            buildFolder = chosen
        } else if has("CMakeLists.txt", in: chosen) {
            folder = chosen
            buildFolder = chosen.appendingPathComponent("build")
        } else {
            return nil
        }
        guard has("CMakeLists.txt", in: folder) else { return nil }
    }
}

/// Reads ninja's "[12/340]" counters. The bootloader is built as a project inside the project and counts
/// separately, so only the largest total is followed.
public struct BuildProgress {
    private var total = 0

    public init() {}

    public mutating func progress(forLine line: String) -> Double? {
        guard let match = line.prefixMatch(of: #/\[(\d+)/(\d+)\]/#),
              let done = Int(match.1), let of = Int(match.2), of > 0, of >= total else { return nil }
        total = of
        return Double(done) / Double(of)
    }
}
