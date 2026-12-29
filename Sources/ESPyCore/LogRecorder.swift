import Foundation

/// Writes a log to a file as it arrives, so that it can run while nobody is looking.
public final class LogRecorder {
    public let url: URL
    /// Set when writing failed; nothing more is written after that.
    public private(set) var failure: Error?
    private let file: FileHandle
    private let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    /// Starts the file with what is already in the log, which has no times.
    public init(url: URL, existing: [String]) throws {
        self.url = url
        try Data(existing.map { $0 + "\n" }.joined().utf8).write(to: url)
        file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
    }

    deinit { try? file.close() }

    public func write(_ line: String, at date: Date = Date()) {
        guard failure == nil else { return }
        do {
            try file.write(contentsOf: Data("\(time.string(from: date))  \(line)\n".utf8))
        } catch {
            failure = error
        }
    }
}
