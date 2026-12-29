import Foundation

/// What the app remembers about one board.
public struct BoardRecord: Codable, Equatable {
    public var nickname: String = ""
    public var buildFolder: String?
    public var lastFlashedProject: String?
    public var lastFlashed: Date?
    /// What the board was last seen to run, and when.
    public var firmware: Firmware?
    public var firmwareSeen: Date?
    /// When the whole flash was erased, if nothing was put on it since.
    public var erased: Date?
    public var hardware: Hardware?
    /// The drawing chosen for this board.
    public var shape: BoardShape?

    public init() {}

    /// The nickname, or else something that still tells boards apart.
    public func name(for device: Device) -> String {
        if !nickname.isEmpty { return nickname }
        return device.mac.map { "Board …" + $0.suffix(5) } ?? device.kind
    }
}

/// Board records, kept as one small JSON file.
public struct BoardStore {
    public private(set) var records: [String: BoardRecord] = [:]
    private let url: URL
    /// When the file was last changed, as of the last read or write.
    private var seen: Date?

    public init(url: URL) {
        self.url = url
        seen = Self.changed(url)
        guard let data = try? Data(contentsOf: url) else { return }
        if let decoded = try? JSONDecoder().decode([String: BoardRecord].self, from: data) {
            records = decoded
        } else {
            // Keep an unreadable file for inspection instead of overwriting it.
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("broken"))
        }
    }

    public static var defaultURL: URL {
        AppFolder.url.appendingPathComponent("boards.json")
    }

    public subscript(id: String) -> BoardRecord {
        get { records[id] ?? BoardRecord() }
        set {
            // The app and the agent server both write here; keep what the other one saved.
            reload()
            records[id] = newValue
            save()
        }
    }

    /// Whether someone else has written the file since it was read.
    public var isStale: Bool { Self.changed(url) != seen }

    public mutating func reload() {
        guard isStale else { return }
        seen = Self.changed(url)
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: BoardRecord].self, from: data) {
            records = decoded
        }
    }

    private static func changed(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private mutating func save() {
        defer { seen = Self.changed(url) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(records).write(to: url, options: .atomic)
    }
}
