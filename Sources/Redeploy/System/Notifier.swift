import AppKit
import RedeployCore
@preconcurrency import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private enum Key {
        static let failureCategory = "failure"
        static let retryAction = "retry"
        static let openLogAction = "openLog"
        static let appID = "appID"
        static let deviceID = "deviceID"
        static let isDefaultDevice = "isDefaultDevice"
        static let log = "log"
    }

    var onRetry: (Target) -> Void = { _ in }

    private let center = UNUserNotificationCenter.current()

    func setUp() {
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Key.failureCategory,
                actions: [
                    UNNotificationAction(identifier: Key.retryAction, title: "Retry"),
                    UNNotificationAction(identifier: Key.openLogAction, title: "Open log"),
                ],
                intentIdentifiers: []
            ),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(_ run: DeployRun, of name: String, target: Target, icon: URL?) {
        if let install = run.install, let duration = run.duration {
            post(
                title: "\(name) redeployed", body: "Good until \(Format.dateTime(install.profile.expiresAt)). Took \(Format.duration(duration)).",
                target: target, log: run.logURL, icon: icon, isFailure: false
            )
        } else if let failure = run.failure {
            post(title: "\(name) deploy failed", body: failure.message, target: target, log: run.logURL, icon: icon, isFailure: true)
        }
    }

    /// For a deploy that failed too early to have a run of its own.
    func postNotStarted(_ name: String, target: Target, _ failure: DeployFailure) {
        post(title: "\(name) deploy failed", body: failure.message, target: target, log: nil, icon: nil, isFailure: true)
    }

    private func post(title: String, body: String, target: Target, log: URL?, icon: URL?, isFailure: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = isFailure ? .default : nil
        content.userInfo = [Key.appID: target.appID, Key.deviceID: target.deviceID, Key.isDefaultDevice: target.isDefaultDevice]
        content.userInfo[Key.log] = log?.path
        if isFailure { content.categoryIdentifier = Key.failureCategory }
        if let attachment = icon.flatMap(Self.attachment) { content.attachments = [attachment] }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// The system takes ownership of an attachment's file, so it gets a throwaway copy.
    private static func attachment(for icon: URL) -> UNNotificationAttachment? {
        let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        guard (try? FileManager.default.copyItem(at: icon, to: copy)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "icon", url: copy)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let target = Target(
            appID: info[Key.appID] as? String ?? "", deviceID: info[Key.deviceID] as? String ?? "",
            isDefaultDevice: info[Key.isDefaultDevice] as? Bool ?? false
        )
        let log = (info[Key.log] as? String).map { URL(fileURLWithPath: $0) }
        let action = response.actionIdentifier
        await MainActor.run {
            if action == Key.retryAction {
                onRetry(target)
            } else if let log {
                NSWorkspace.shared.open(log)
            }
        }
    }
}
