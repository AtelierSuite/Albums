import AppKit
import Foundation
import UserNotifications

@MainActor
enum MCPNotifications {

    private static let runningIdentifier = "com.tsubuzaki.IllustMate.mcp.running"
    private static let suppressAlertKey = "MCPServerSuppressRunningAlert"

    @discardableResult
    static func sendServerStarted(port: UInt16) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert])
        }
        let freshStatus = await center.notificationSettings().authorizationStatus
        guard freshStatus == .authorized || freshStatus == .provisional else { return false }

        let request = UNNotificationRequest(identifier: runningIdentifier, content: content(port: port), trigger: nil)
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    static func showRunningAlert(port: UInt16) {
        guard !UserDefaults.standard.bool(forKey: suppressAlertKey) else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = MacText.string("MCP.Notification.Title")
        alert.informativeText = String(format: MacText.string("MCP.Notification.Running"), Int(port))
        alert.showsSuppressionButton = true
        let completion: (NSApplication.ModalResponse) -> Void = { _ in
            if alert.suppressionButton?.state == .on {
                UserDefaults.standard.set(true, forKey: suppressAlertKey)
            }
        }
        if let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }

    static func clearRunningNotification() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [runningIdentifier])
    }

    private static func content(port: UInt16) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = MacText.string("MCP.Notification.Title")
        content.body = String(format: MacText.string("MCP.Notification.Running"), Int(port))
        return content
    }
}
