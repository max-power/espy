import XCTest
@testable import ESPyCore

final class HardwareTests: XCTestCase {
    func testReadsWhatEsptoolSays() {
        var hardware = Hardware()
        let output = """
        Connected to ESP32-S3 on /dev/cu.usbmodem101:
        Chip type:          ESP32-S3 (QFN56) (revision v0.2)
        Features:           Wi-Fi, BT 5 (LE), Dual Core + LP Core, 240MHz, Embedded PSRAM 8MB (AP_3v3)
        MAC:                aa:bb:cc:dd:ee:ff
        Detected flash size: 16MB
        """
        output.split(separator: "\n").forEach { hardware.read(String($0)) }
        XCTAssertEqual(hardware.chip, "ESP32-S3")
        XCTAssertEqual(hardware.revision, "v0.2")
        XCTAssertEqual(hardware.psram, "8 MB")
        XCTAssertEqual(hardware.clock, "240 MHz")
        XCTAssertEqual(hardware.cores, "Dual Core + LP Core")
        XCTAssertEqual(hardware.wireless, "Wi-Fi, BT 5 (LE)")
        XCTAssertEqual(hardware.flash, "16 MB")
        XCTAssertEqual(hardware.mac, "aa:bb:cc:dd:ee:ff")
        XCTAssertFalse(hardware.read("Chip type:          ESP32-S3 (QFN56) (revision v0.2)"))
    }

    func testAnotherChipForgetsTheOldOne() {
        var hardware = Hardware()
        hardware.read("Chip type:          ESP32-S3 (QFN56) (revision v0.2)")
        hardware.read("Detected flash size: 16MB")
        hardware.read("Chip type:          ESP32-C3 (QFN32) (revision v0.4)")
        XCTAssertEqual(hardware.chip, "ESP32-C3")
        XCTAssertNil(hardware.flash)
    }

    func testFlashSizeFromABackup() {
        XCTAssertEqual(Hardware.flashSize(ofBackup: 33_554_432), "32 MB")
        XCTAssertNil(Hardware.flashSize(ofBackup: 1234))
    }

    func testPhotosAreCopiedAndRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("mine.png")
        try Data([1, 2, 3]).write(to: source)
        let photos = BoardPhotos(folder: folder.appendingPathComponent("Pictures"))
        XCTAssertNil(photos.photo(for: "aa:bb"))
        try photos.set(source, for: "aa:bb")
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(photos.photo(for: "aa:bb"))), Data([1, 2, 3]))
        XCTAssertThrowsError(try photos.set(folder.appendingPathComponent("gone.png"), for: "aa:bb"))
        XCTAssertNotNil(photos.photo(for: "aa:bb"))
        try photos.remove(for: "aa:bb")
        XCTAssertNil(photos.photo(for: "aa:bb"))
    }
}
