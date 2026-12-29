import Foundation

/// What hides in the About window.
public enum EasterEgg {
    public static let clicksToWake = 5

    /// The chip's made-up boot log, in the shape of ESP-IDF's.
    public static func bootLog(boards: [String]) -> [String] {
        let greeting = boards.isEmpty ? "no boards around. it gets lonely in here"
            : "\(boards.joined(separator: ", ")) \(boards.count == 1 ? "says" : "say") hi"
        return [
            "I (0) boot: ESPY second stage bootloader",
            "I (42) espy: found 1 curious human",
            "I (128) eyes: calibrating... 2 of 2",
            "I (256) boards: \(greeting)",
            "W (384) coffee: level low",
            "E (512) sleep: not found, will retry at night",
            "I (640) solder: no bridges detected (did not look very hard)",
            "I (1024) main_task: returned from app_main()",
        ]
    }

    /// How far a pupil moves from the middle of its eye to look at something `dx`, `dy` away.
    /// It reaches the rim once the target is `near` away.
    public static func gaze(dx: Double, dy: Double, reach: Double, near: Double = 150) -> (x: Double, y: Double) {
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0 else { return (0, 0) }
        let length = reach * min(distance / near, 1)
        return (dx / distance * length, dy / distance * length)
    }
}
