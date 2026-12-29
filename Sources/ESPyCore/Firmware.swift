import Foundation

/// The app an ESP-IDF image says it is: its "app description", which the build puts near the start.
public struct Firmware: Codable, Equatable {
    public var project: String
    public var version: String
    /// The build date and time as the compiler wrote them, such as "Dec 28 2026 21:26:00".
    public var built: String
    public var idfVersion: String

    public init(project: String, version: String, built: String, idfVersion: String) {
        self.project = project
        self.version = version
        self.built = built
        self.idfVersion = idfVersion
    }

    /// Where the description sits in an app image: after the image header and the first segment header.
    static let descriptionOffset = 0x20

    /// Nil if this is not the start of an ESP-IDF app image.
    public init?(imageStart data: Data) {
        let bytes = [UInt8](data)
        let at = Self.descriptionOffset
        guard bytes.count >= at + 144, bytes[0] == 0xE9,
              bytes[at..<at + 4].elementsEqual([0x32, 0x54, 0xCD, 0xAB]) else { return nil }
        func text(_ offset: Int, _ length: Int) -> String {
            String(decoding: bytes[(at + offset)..<(at + offset + length)].prefix { $0 != 0 }, as: UTF8.self)
        }
        version = text(16, 32)
        project = text(48, 32)
        built = [text(96, 16), text(80, 16)].filter { !$0.isEmpty }.joined(separator: " ")
        idfVersion = text(112, 32)
    }

    /// The app in an image file, such as `build/app.bin`.
    public static func ofImage(at url: URL) -> Firmware? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        return (try? file.read(upToCount: 256)).flatMap { Firmware(imageStart: $0) }
    }

    /// The app that would start, in a copy of a board's flash: a whole backup, or one with only the parts
    /// that matter here filled in. Nil if there is no partition table or no ESP-IDF app.
    public static func inFlash(at url: URL) -> Firmware? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        func read(_ offset: Int, _ length: Int) -> [UInt8] {
            guard (try? file.seek(toOffset: UInt64(offset))) != nil,
                  let data = try? file.read(upToCount: length) else { return [] }
            return [UInt8](data)
        }
        let partitions = Partition.table(read(Partition.tableOffset, 0xC00))
        guard let app = Partition.starting(partitions, otaData: { read($0, 32) }) else { return nil }
        return Firmware(imageStart: Data(read(app.offset, 256)))
    }
}

/// One entry of the partition table.
struct Partition: Equatable {
    static let tableOffset = 0x8000

    let type: UInt8
    let subtype: UInt8
    let offset: Int

    static func table(_ bytes: [UInt8]) -> [Partition] {
        var result: [Partition] = []
        for start in stride(from: 0, to: bytes.count - 31, by: 32) {
            guard bytes[start] == 0xAA, bytes[start + 1] == 0x50 else { break }
            result.append(Partition(type: bytes[start + 2], subtype: bytes[start + 3],
                                    offset: Int(word(bytes, start + 4))))
        }
        return result
    }

    /// The app the bootloader picks: the OTA slot the "otadata" partition points to, else the factory app.
    static func starting(_ partitions: [Partition], otaData: (Int) -> [UInt8]) -> Partition? {
        let apps = partitions.filter { $0.type == 0 }
        let slots = apps.filter { (0x10...0x1F).contains($0.subtype) }.sorted { $0.subtype < $1.subtype }
        if !slots.isEmpty, let data = partitions.first(where: { $0.type == 1 && $0.subtype == 0 }) {
            // Two copies, a sector apart; the valid one with the higher sequence number counts.
            let sequences = [0, 0x1000].compactMap { sector -> UInt32? in
                let entry = otaData(data.offset + sector)
                guard entry.count == 32 else { return nil }
                let sequence = word(entry, 0), state = word(entry, 24)
                // States 3 and 4 mark an update that was rejected.
                guard sequence != .max, sequence > 0, state != 3, state != 4,
                      word(entry, 28) == checksum(Array(entry[0..<4])) else { return nil }
                return sequence
            }
            if let newest = sequences.max() { return slots[Int(newest - 1) % slots.count] }
        }
        return apps.first { $0.subtype == 0 } ?? slots.first
    }

    static func word(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[at + $1]) << (8 * $1) }
    }

    /// The CRC-32 the chip's ROM uses for otadata.
    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}
