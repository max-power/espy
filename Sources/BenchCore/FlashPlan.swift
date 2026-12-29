import Foundation

public struct FlashError: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// What `idf.py build` says should be written to the chip.
public struct FlashPlan: Equatable {
    public struct Segment: Equatable {
        public let offset: Int
        public let file: URL
        public let size: Int
    }

    public let buildFolder: URL
    public let project: String
    public let chip: String
    public let before: String
    public let after: String
    public let stub: Bool
    public let writeArgs: [String]
    /// Sorted by flash offset.
    public let segments: [Segment]
    public let built: Date?

    public var totalSize: Int { segments.reduce(0) { $0 + $1.size } }

    private struct Args: Decodable {
        struct Extra: Decodable { let chip: String; let before: String?; let after: String?; let stub: Bool? }
        struct Part: Decodable { let encrypted: String? }
        let write_flash_args: [String]
        let flash_files: [String: String]
        let extra_esptool_args: Extra
        let app: Part?
        let bootloader: Part?
    }

    private struct Description: Decodable { let project_name: String? }

    /// Accepts either the project folder or its build folder.
    public static func load(from folder: URL) throws -> FlashPlan {
        let manager = FileManager.default
        let candidates = [folder.appendingPathComponent("build"), folder]
        guard let build = candidates.first(where: {
            manager.fileExists(atPath: $0.appendingPathComponent("flasher_args.json").path)
        }) else {
            throw FlashError("No flasher_args.json in \(folder.lastPathComponent). Build the project first.")
        }

        let args: Args
        do {
            args = try JSONDecoder().decode(Args.self, from: Data(contentsOf: build.appendingPathComponent("flasher_args.json")))
        } catch {
            throw FlashError("Could not read flasher_args.json: \(error.localizedDescription)")
        }
        if args.app?.encrypted == "true" || args.bootloader?.encrypted == "true" {
            throw FlashError("This build uses flash encryption, which ESP Bench does not handle. Use idf.py.")
        }

        var built: Date?
        var segments: [Segment] = []
        for (key, name) in args.flash_files {
            let hex = key.lowercased().hasPrefix("0x") ? String(key.dropFirst(2)) : key
            guard let offset = Int(hex, radix: 16) else { throw FlashError("Bad flash offset \(key).") }
            let file = build.appendingPathComponent(name)
            guard let attributes = try? manager.attributesOfItem(atPath: file.path),
                  let size = attributes[.size] as? Int else {
                throw FlashError("\(name) is missing from the build folder. Build the project again.")
            }
            if let date = attributes[.modificationDate] as? Date { built = max(built ?? date, date) }
            segments.append(Segment(offset: offset, file: file, size: size))
        }
        guard !segments.isEmpty else { throw FlashError("flasher_args.json lists no files to flash.") }

        let description = (try? Data(contentsOf: build.appendingPathComponent("project_description.json")))
            .flatMap { try? JSONDecoder().decode(Description.self, from: $0) }

        return FlashPlan(
            buildFolder: build,
            project: description?.project_name ?? build.deletingLastPathComponent().lastPathComponent,
            chip: args.extra_esptool_args.chip,
            before: args.extra_esptool_args.before ?? "default-reset",
            after: args.extra_esptool_args.after ?? "hard-reset",
            stub: args.extra_esptool_args.stub ?? true,
            writeArgs: args.write_flash_args,
            segments: segments.sorted { $0.offset < $1.offset },
            built: built)
    }

    public func esptoolArguments(port: String, baud: Int) -> [String] {
        var result = ["--chip", chip, "--port", port, "--baud", String(baud), "--before", before, "--after", after]
        if !stub { result.append("--no-stub") }
        result.append("write-flash")
        result += writeArgs
        for segment in segments {
            result += [String(format: "0x%x", segment.offset), segment.file.path]
        }
        return result
    }

    /// Overall progress (0...1) from one of esptool's "Writing at 0x… 12.5%" lines.
    public func progress(forLine line: String) -> Double? {
        guard let match = line.firstMatch(of: #/Writing at 0x([0-9a-fA-F]+).*?([0-9]+(?:\.[0-9]+)?)%/#),
              let address = Int(match.1, radix: 16),
              let percent = Double(match.2),
              let index = segments.lastIndex(where: { $0.offset <= address }),
              totalSize > 0 else { return nil }
        let done = segments[..<index].reduce(0) { $0 + $1.size }
        return (Double(done) + Double(segments[index].size) * percent / 100) / Double(totalSize)
    }
}
