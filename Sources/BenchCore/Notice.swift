/// A long job on a board, the kind worth a notification.
public enum Job: Equatable {
    case build(String)
    case flash(String)
    case backUp
    case restore
    case erase
}

/// What to tell the user when a job ends.
public struct Notice: Equatable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    /// Nil if there is nothing to say: the user cancelled, or a flash follows this build.
    public static func finished(_ job: Job, board: String, succeeded: Bool,
                                cancelled: Bool = false, flashFollows: Bool = false) -> Notice? {
        if cancelled { return nil }
        let outcome = succeeded ? "finished" : "failed"
        switch job {
        case .build(let project):
            if succeeded && flashFollows { return nil }
            return Notice(title: "Build \(outcome)", body: "\(project) for \(board)")
        case .flash(let project):
            return Notice(title: "Flash \(outcome)", body: "\(project) on \(board)")
        case .backUp:
            return Notice(title: "Backup \(outcome)", body: board)
        case .restore:
            return Notice(title: "Restore \(outcome)", body: board)
        case .erase:
            return Notice(title: "Erase \(outcome)", body: board)
        }
    }
}
