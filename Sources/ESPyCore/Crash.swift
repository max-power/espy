import CryptoKit
import Foundation

/// Reading what a crashing chip prints.
public enum Crash {
    /// Starts every line this app adds to explain a crash.
    public static let marker = "↳ "

    /// The code addresses on a line of a crash report. Xtensa chips print a "Backtrace:" of
    /// address:stack pairs; RISC-V chips have none, so their two code registers are used.
    public static func addresses(in line: String) -> [String] {
        if line.hasPrefix("Backtrace:") {
            return line.matches(of: #/(0x[0-9a-fA-F]{8}):0x[0-9a-fA-F]{8}/#).map { String($0.1) }
        }
        if line.hasPrefix("MEPC") {
            return line.matches(of: #/(?:MEPC|RA)\s*:\s*(0x[0-9a-fA-F]{8})/#).map { String($0.1) }
        }
        return []
    }

    /// The start of the program's hash, printed at boot and after a crash.
    public static func elfHash(in line: String) -> String? {
        line.firstMatch(of: #/ELF file SHA256:\s*([0-9a-fA-F]{7,64})/#).map { $0.1.lowercased() }
    }

    /// The lines to put under a crash: where each address is in the code, or why that cannot be told.
    /// Takes a moment, as it starts the toolchain.
    public static func decoded(_ addresses: [String], hash: String?, buildFolder: String?, idf: IDF?) -> [String] {
        guard let buildFolder, let project = Project(URL(fileURLWithPath: buildFolder)) else {
            return [marker + "Choose this board's project to decode the crash."]
        }
        guard let symbols = CrashSymbols(buildFolder: project.buildFolder) else {
            return [marker + "Build \(project.folder.lastPathComponent) to decode the crash."]
        }
        if let hash, !symbols.matches(hash: hash) {
            return [marker + "Not decoded: the board runs another build than the one in "
                    + "\(project.folder.lastPathComponent). Build and flash it, then reproduce the crash."]
        }
        do {
            guard let idf else { throw FlashError("ESP-IDF was not found.") }
            let output = try idf.run(symbols.tool, ["-pfiaC", "-e", symbols.elf.path] + addresses)
            var result = explain(output, folders: [(symbols.projectFolder, ""), (idf.path, "esp-idf/")])
            if hash == nil { result.append(marker + "Could not check that this build is what runs.") }
            return result
        } catch {
            return [marker + "Not decoded: \(error.localizedDescription)"]
        }
    }

    /// Makes `addr2line -pfiaC` output readable, with paths relative to the given folders.
    public static func explain(_ output: String, folders: [(path: String, name: String)]) -> [String] {
        output.split(separator: "\n").map { line in
            var text = line.trimmingCharacters(in: .whitespaces)
            for folder in folders {
                text = text.replacingOccurrences(of: folder.path + "/", with: folder.name)
            }
            return marker + text.replacingOccurrences(of: ": ?? ??:0", with: ": not in this app (ROM, for example)")
        }
    }
}

/// What a build folder offers for decoding.
public struct CrashSymbols: Equatable {
    public let elf: URL
    /// Such as "xtensa-esp32s3-elf-addr2line".
    public let tool: String
    public let projectFolder: String

    public init?(buildFolder: URL) {
        struct Description: Decodable {
            let app_elf: String
            let monitor_toolprefix: String
            let project_path: String
        }
        guard let data = try? Data(contentsOf: buildFolder.appendingPathComponent("project_description.json")),
              let found = try? JSONDecoder().decode(Description.self, from: data) else { return nil }
        elf = buildFolder.appendingPathComponent(found.app_elf)
        tool = found.monitor_toolprefix + "addr2line"
        projectFolder = found.project_path
        guard FileManager.default.fileExists(atPath: elf.path) else { return nil }
    }

    /// Whether this is the program whose hash starts with `prefix`.
    public func matches(hash prefix: String) -> Bool {
        guard let data = try? Data(contentsOf: elf, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined().hasPrefix(prefix.lowercased())
    }
}
