import Foundation
import UserNotifications

@MainActor
enum MCPNotifications {

    private static let runningIdentifier = "com.tsubuzaki.IllustMate.mcp.running"

    static func sendServerStarted(port: UInt16) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert])
        }
        let freshStatus = await center.notificationSettings().authorizationStatus
        guard freshStatus == .authorized || freshStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = MacText.string("MCP.Notification.Title")
        content.body = String(format: MacText.string("MCP.Notification.Running"), Int(port))
        let request = UNNotificationRequest(identifier: runningIdentifier, content: content, trigger: nil)
        try? await center.add(request)
    }

    static func clearRunningNotification() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [runningIdentifier])
    }
}
