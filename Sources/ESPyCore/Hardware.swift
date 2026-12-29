import Foundation

/// What esptool says a board is made of.
public struct Hardware: Codable, Equatable {
    public var chip: String?
    public var revision: String?
    public var flash: String?
    public var psram: String?
    public var clock: String?
    public var cores: String?
    public var wireless: String?
    public var mac: String?

    public init() {}

    /// Takes in one line of esptool's output. True if it told something new.
    @discardableResult
    public mutating func read(_ line: String) -> Bool {
        let before = self
        let line = line.trimmingCharacters(in: .whitespaces)
        func value(_ label: String) -> String? {
            line.hasPrefix(label) ? line.dropFirst(label.count).trimmingCharacters(in: .whitespaces) : nil
        }
        if let text = value("Chip type:") {
            // "ESP32-S3 (QFN56) (revision v0.2)"
            let name = text.components(separatedBy: " (")[0]
            // Another chip behind the same serial adapter: what belonged to the old one is gone.
            if let chip, chip != name { self = Hardware() }
            chip = name
            revision = text.range(of: #"v[0-9]+\.[0-9]+"#, options: .regularExpression).map { String(text[$0]) }
        } else if let text = value("Features:") {
            let features = text.components(separatedBy: ", ")
            psram = features.first { $0.contains("PSRAM") }
                .flatMap { feature in
                    feature.range(of: #"[0-9]+MB"#, options: .regularExpression).map { Self.spaced(String(feature[$0])) }
                }
            clock = features.first { $0.hasSuffix("MHz") }.map(Self.spaced)
            cores = features.first { $0.contains("Core") }
            let radios = features.filter { $0.hasPrefix("Wi-Fi") || $0.hasPrefix("BT") || $0.contains("802.15.4") }
            wireless = radios.isEmpty ? nil : radios.joined(separator: ", ")
        } else if let text = value("MAC:") {
            mac = text.lowercased()
        } else if let text = value("Detected flash size:") {
            flash = Self.spaced(text)
        }
        return self != before
    }

    /// "16MB" as "16 MB".
    private static func spaced(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=[0-9])(?=[A-Za-z])"#, with: " ", options: .regularExpression)
    }

    /// The size of a whole-flash backup is the size of the flash.
    public static func flashSize(ofBackup bytes: Int) -> String? {
        bytes >= 1 << 20 && bytes % (1 << 20) == 0 ? "\(bytes >> 20) MB" : nil
    }
}

/// The drawing shown for a board that has no photo.
public enum BoardShape: String, Codable, CaseIterable {
    case devKit, display, round

    public var title: String {
        switch self {
        case .devKit: return "Dev board"
        case .display: return "Screen"
        case .round: return "Round screen"
        }
    }
}

/// The user's own photos of boards, copied next to the other data.
public struct BoardPhotos {
    private let folder: URL

    public init(folder: URL = AppFolder.url.appendingPathComponent("Pictures")) {
        self.folder = folder
    }

    private func url(_ id: String) -> URL {
        folder.appendingPathComponent(id.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-"))
    }

    public func photo(for id: String) -> URL? {
        let url = url(id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func set(_ source: URL, for id: String) throws {
        // Read first, so that a failure leaves the old photo.
        let data = try Data(contentsOf: source)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(id), options: .atomic)
    }

    public func remove(for id: String) throws {
        if photo(for: id) != nil { try FileManager.default.removeItem(at: url(id)) }
    }
}
