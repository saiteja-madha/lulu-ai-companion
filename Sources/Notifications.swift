import Foundation
import UserNotifications

final class NotificationBridge: NSObject, UNUserNotificationCenterDelegate {
    weak var owner: Companion?
    let center = UNUserNotificationCenter.current()
    func configure() {
        center.delegate = self
        center.setNotificationCategories([])
        center.removeAllDeliveredNotifications(); center.removeAllPendingNotificationRequests()
    }
    func post(_ e:LiveAlert,_ a:Advice) {
        let content = UNMutableNotificationContent()
        content.title = "\(e.connection.name) — \(a.action == .review ? "Needs review" : a.action.rawValue.capitalized + " recommended")"
        content.subtitle = "\(e.connection.endpoint) · \(e.connection.port)"
        content.body = String(a.reason.prefix(220)) + "\nDecide in LuLu."
        content.userInfo = ["alert":e.id.uuidString]
        center.add(UNNotificationRequest(identifier:e.id.uuidString,content:content,trigger:nil))
    }
    func remove(_ ids:Set<UUID>) {
        let keys = ids.map(\.uuidString); center.removeDeliveredNotifications(withIdentifiers:keys); center.removePendingNotificationRequests(withIdentifiers:keys)
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) { completionHandler([.banner,.list]) }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping ()->Void) {
        let action = response.actionIdentifier
        let id = (response.notification.request.content.userInfo["alert"] as? String).flatMap(UUID.init(uuidString:))
        Task { @MainActor [weak self] in
            defer { completionHandler() }
            guard action == UNNotificationDefaultActionIdentifier else { return }
            self?.owner?.openReview(id)
        }
    }
}
