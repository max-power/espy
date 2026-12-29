import Foundation

/// Turns a serial byte stream into lines, without ANSI colour codes.
public struct LogBuffer {
    public struct Line: Identifiable, Equatable {
        public let id: Int
        public let text: String

        /// ESP-IDF log lines start with their level: "E (123) tag: …".
        public var level: Character? {
            guard let first = text.first, "EWIDV".contains(first), text.dropFirst().hasPrefix(" (") else { return nil }
            return first
        }
    }

    public private(set) var lines: [Line] = []
    private var pending = Data()
    private var nextID = 0
    private let limit: Int

    public init(limit: Int = 5000) { self.limit = limit }

    /// Gets every new line, the app's own included.
    public var onLine: ((String) -> Void)?

    /// How many lines were ever added; also the id the next one gets.
    public var added: Int { nextID }

    /// Puts lines of the app's own right after the line with this id, or at the end if it has gone.
    public mutating func insert(_ texts: [String], after id: Int) {
        var index = lines.firstIndex { $0.id == id }.map { $0 + 1 } ?? lines.count
        for text in texts {
            lines.insert(Line(id: nextID, text: text), at: index)
            onLine?(text)
            nextID += 1
            index += 1
        }
    }

    /// The text received since the last line end.
    public var partial: String { Self.clean(pending) }

    public var text: String {
        (lines.map(\.text) + (partial.isEmpty ? [] : [partial])).joined(separator: "\n")
    }

    public mutating func append(_ data: Data) {
        for byte in data {
            if byte == 0x0A {
                flush()
            } else {
                pending.append(byte)
                if pending.count >= 4096 { flush() }
            }
        }
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
    }

    /// Adds a line of the app's own, after whatever the board had sent so far.
    public mutating func note(_ message: String) {
        if !pending.isEmpty { flush() }
        add("— \(message) —")
    }

    public mutating func clear() {
        lines.removeAll()
        pending.removeAll()
    }

    private mutating func flush() {
        add(Self.clean(pending))
        pending.removeAll(keepingCapacity: true)
    }

    private mutating func add(_ text: String) {
        lines.append(Line(id: nextID, text: text))
        nextID += 1
        onLine?(text)
    }

    private static func clean(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
            .replacing(#/\x1B\[[0-9;]*[A-Za-z]/#, with: "")
            .replacing("\r", with: "")
    }
}
