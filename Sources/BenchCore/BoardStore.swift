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

    public init() {}
}

/// Board records, kept as one small JSON file.
public struct BoardStore {
    public private(set) var records: [String: BoardRecord] = [:]
    private let url: URL

    public init(url: URL) {
        self.url = url
        guard let data = try? Data(contentsOf: url) else { return }
        if let decoded = try? JSONDecoder().decode([String: BoardRecord].self, from: data) {
            records = decoded
        } else {
            // Keep an unreadable file for inspection instead of overwriting it.
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("broken"))
        }
    }

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ESP Bench/boards.json")
    }

    public subscript(id: String) -> BoardRecord {
        get { records[id] ?? BoardRecord() }
        set {
            records[id] = newValue
            save()
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(records).write(to: url, options: .atomic)
    }
}
