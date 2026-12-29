import AppKit
import BenchCore
import UserNotifications

/// Posts macOS notifications. The system shows them only while another app is in front.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called with the board's id when a notification is clicked.
    var onOpen: ((String) -> Void)?
    // Notifications need an app bundle; run without one, the center would crash.
    private let center: UNUserNotificationCenter? = Bundle.main.bundleIdentifier == nil ? nil : .current()

    override init() {
        super.init()
        center?.delegate = self
    }

    /// Asks the first time; afterwards macOS remembers the answer.
    func requestPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { granted, error in
            NSLog("Notifications allowed: %d %@", granted ? 1 : 0, error?.localizedDescription ?? "")
        }
    }

    func post(_ notice: Notice, boardID: String) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.userInfo = ["board": boardID]
        center?.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
            NSLog("Notification \"%@\": %@", notice.title, error?.localizedDescription ?? "handed to macOS")
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let board = response.notification.request.content.userInfo["board"] as? String
        DispatchQueue.main.async {
            NSApp.activate()
            if let board { self.onOpen?(board) }
            completionHandler()
        }
    }
}
