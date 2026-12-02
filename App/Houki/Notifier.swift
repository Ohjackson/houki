import Foundation
import UserNotifications

/// Sends plan notifications with a Clean button.
final class Notifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let planCategory = "HOUKI_PLAN"
    static let infoCategory = "HOUKI_INFO"
    static let cleanAction = "CLEAN"

    var onClean: (@Sendable (String) -> Void)?

    func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let clean = UNNotificationAction(identifier: Self.cleanAction, title: String(localized: "Clean"), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.planCategory, actions: [clean], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.infoCategory, actions: [], intentIdentifiers: []),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(title: String, body: String, module: String, canClean: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = canClean ? Self.planCategory : Self.infoCategory
        content.userInfo = ["module": module]
        let request = UNNotificationRequest(identifier: "houki.\(module)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == Self.cleanAction,
           let module = response.notification.request.content.userInfo["module"] as? String {
            onClean?(module)
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
