import Foundation

/// A complete firmware someone downloaded: bootloader, partition table and app in one `.bin`,
/// to be written from the start of the flash.
public struct FirmwareFile: Equatable {
    public let url: URL
    /// As esptool calls it, such as "esp32s3".
    public let chip: String
    public let size: Int
    public let app: Firmware?

    /// Chip IDs from the image header, as in esptool's targets.
    static let chips: [UInt16: String] = [
        0: "esp32", 2: "esp32s2", 5: "esp32c3", 9: "esp32s3", 12: "esp32c2", 13: "esp32c6",
        16: "esp32h2", 18: "esp32p4", 20: "esp32c61", 23: "esp32c5",
    ]

    public init(_ url: URL) throws {
        let name = url.lastPathComponent
        guard let file = try? FileHandle(forReadingFrom: url),
              let size = try? file.seekToEnd() else { throw FlashError("\(name) cannot be read.") }
        defer { try? file.close() }
        func read(_ offset: Int, _ length: Int) -> [UInt8] {
            guard (try? file.seek(toOffset: UInt64(offset))) != nil,
                  let data = try? file.read(upToCount: length) else { return [] }
            return [UInt8](data)
        }

        guard !Partition.table(read(Partition.tableOffset, 0xC00)).isEmpty else {
            if Firmware(imageStart: Data(read(0, 256))) != nil {
                throw FlashError("\(name) is only the app part of a firmware. Get the full or “merged” .bin, "
                                 + "or build the project and flash that.")
            }
            throw FlashError("\(name) is not a full ESP firmware image: it has no partition table.")
        }
        // The bootloader starts at 0, 0x1000 or 0x2000, depending on the chip.
        let header = [0, 0x1000, 0x2000].lazy.map { read($0, 24) }.first { $0.count == 24 && $0[0] == 0xE9 }
        guard let header, let chip = Self.chips[UInt16(header[12]) | UInt16(header[13]) << 8] else {
            throw FlashError("\(name) has no bootloader for a chip this app knows.")
        }
        self.url = url
        self.chip = chip
        self.size = Int(size)
        app = Firmware.inFlash(at: url)
    }

    /// Naming the chip makes esptool refuse a board with a different one.
    public func esptoolArguments(port: String, baud: Int) -> [String] {
        ["--chip", chip, "--port", port, "--baud", String(baud), "write-flash", "0x0", url.path]
    }
}
