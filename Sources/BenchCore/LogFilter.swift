/// Which lines of a log to show.
public struct LogFilter: Equatable {
    public enum Severity: CaseIterable {
        case all, warnings, errors
    }

    public var search = ""
    public var severity = Severity.all

    public init(search: String = "", severity: Severity = .all) {
        self.search = search
        self.severity = severity
    }

    public var isActive: Bool { !search.isEmpty || severity != .all }

    public func matches(_ line: LogBuffer.Line) -> Bool {
        switch severity {
        case .all: break
        case .warnings: guard line.level == "W" || Self.isError(line) else { return false }
        case .errors: guard Self.isError(line) else { return false }
        }
        return search.isEmpty || line.text.range(of: search, options: .caseInsensitive) != nil
    }

    /// Error lines, and what a crashing chip prints without a level.
    private static func isError(_ line: LogBuffer.Line) -> Bool {
        line.level == "E" || [Crash.marker, "Guru Meditation", "abort()", "assert failed", "Backtrace:", "ESP_ERROR_CHECK failed"]
            .contains { line.text.hasPrefix($0) }
    }
}
