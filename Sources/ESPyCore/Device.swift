import Foundation
import IOKit
import IOKit.serial

/// A USB serial port, usually with an ESP32 behind it.
public struct Device: Identifiable, Hashable {
    public let port: String
    public let vendorID: Int
    public let productID: Int
    public let usbSerial: String?
    public let productName: String?

    public init(port: String, vendorID: Int, productID: Int, usbSerial: String?, productName: String?) {
        self.port = port
        self.vendorID = vendorID
        self.productID = productID
        self.usbSerial = usbSerial
        self.productName = productName
    }

    public static let espressifVendorID = 0x303A
    public static let raspberryPiVendorID = 0x2E8A
    /// The Picoprobe and Debug Probe: serial adapters, which may well have an ESP32 behind them.
    private static let raspberryPiProbeIDs: Set<Int> = [0x0004, 0x000C]

    /// A Raspberry Pi chip (RP2040 or RP2350) on its own USB. esptool cannot talk to it.
    public var isRaspberryPi: Bool {
        vendorID == Self.raspberryPiVendorID && !Self.raspberryPiProbeIDs.contains(productID)
    }

    /// Espressif's built-in USB reports the chip's MAC as its serial number,
    /// so the board can be recognised without talking to (and resetting) it.
    public var mac: String? {
        guard vendorID == Self.espressifVendorID, let serial = usbSerial else { return nil }
        let parts = serial.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isHexDigit) }) else { return nil }
        return serial.lowercased()
    }

    /// Stable key for remembering a board. For USB-UART bridges it identifies the adapter.
    public var id: String {
        if let mac { return mac }
        return String(format: "usb:%04x:%04x:", vendorID, productID) + (usbSerial ?? port)
    }

    public var kind: String {
        if isRaspberryPi { return "Raspberry Pi board" }
        switch vendorID {
        case Self.espressifVendorID: return "Espressif USB"
        case 0x10C4: return "CP210x bridge"
        case 0x1A86: return "CH34x bridge"
        case 0x0403: return "FTDI bridge"
        default: return productName ?? "USB serial"
        }
    }

    public var shortPort: String { port.replacingOccurrences(of: "/dev/cu.", with: "") }
}

public enum DeviceScanner {
    /// All serial ports that sit on a USB device (Bluetooth and debug ports are left out).
    public static func scan() -> [Device] {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching(kIOSerialBSDServiceValue)
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var devices: [Device] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let port = property(service, kIOCalloutDeviceKey) as? String,
                  let vendor = inherited(service, "idVendor") as? Int,
                  let product = inherited(service, "idProduct") as? Int else { continue }
            devices.append(Device(
                port: port, vendorID: vendor, productID: product,
                usbSerial: inherited(service, "USB Serial Number") as? String,
                productName: inherited(service, "USB Product Name") as? String))
        }
        return devices.sorted { $0.port < $1.port }
    }

    private static func property(_ service: io_object_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func inherited(_ service: io_object_t, _ key: String) -> Any? {
        IORegistryEntrySearchCFProperty(
            service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }
}
