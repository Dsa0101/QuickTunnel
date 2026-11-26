import Foundation
@preconcurrency import UserNotifications

@MainActor
public final class ApprovalNotificationService: NSObject {
    public nonisolated static let categoryIdentifier = "QUICK_TUNNEL_APPROVAL"
    public nonisolated static let approveActionIdentifier = "QUICK_TUNNEL_APPROVE"
    public nonisolated static let denyActionIdentifier = "QUICK_TUNNEL_DENY"
    private nonisolated static let tokenUserInfoKey = "qt_token"
    private nonisolated static let notificationIDPrefix = "quicktunnel-req-"

    public var onNotificationDecision: (@MainActor (String, Bool) -> Void)?

    private var hasConfigured = false

    private var isNotificationCenterAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public func configureAndRequestPermission() {
        guard isNotificationCenterAvailable else { return }
        let center = UNUserNotificationCenter.current()

        if !hasConfigured {
            hasConfigured = true
            let approveAction = UNNotificationAction(
                identifier: Self.approveActionIdentifier,
                title: "Approve",
                options: []
            )
            let denyAction = UNNotificationAction(
                identifier: Self.denyActionIdentifier,
                title: "Deny",
                options: [.destructive]
            )
            let category = UNNotificationCategory(
                identifier: Self.categoryIdentifier,
                actions: [approveAction, denyAction],
                intentIdentifiers: [],
                options: []
            )

            Task { @MainActor in
                let activeCenter = UNUserNotificationCenter.current()
                var updated = await activeCenter.notificationCategories()
                updated.insert(category)
                activeCenter.setNotificationCategories(updated)
            }

            if center.delegate !== self {
                center.delegate = self
            }
        }

        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    public func postRequestNotification(_ request: PendingApprovalRequest) {
        guard isNotificationCenterAvailable else { return }
        configureAndRequestPermission()

        let content = UNMutableNotificationContent()
        content.title = "Quick Tunnel — Connection Request"
        content.body = "\(request.deviceLabel) waiting for approval • PIN \(request.code)"
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = [Self.tokenUserInfoKey: request.id]

        let notificationRequest = UNNotificationRequest(
            identifier: Self.notificationIDPrefix + request.id,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(notificationRequest)
    }

    public func removeNotification(for token: String) {
        guard isNotificationCenterAvailable else { return }
        let id = Self.notificationIDPrefix + token
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    public func cancelAllNotifications() {
        guard isNotificationCenterAvailable else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            let pendingIDs = pending.map(\.identifier).filter { $0.hasPrefix(Self.notificationIDPrefix) }
            if !pendingIDs.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
            }

            let delivered = await center.deliveredNotifications()
            let deliveredIDs = delivered.map { $0.request.identifier }.filter { $0.hasPrefix(Self.notificationIDPrefix) }
            if !deliveredIDs.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)
            }
        }
    }
}

extension ApprovalNotificationService: UNUserNotificationCenterDelegate {
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.content.categoryIdentifier == Self.categoryIdentifier {
            completionHandler([.banner, .sound, .list])
        } else {
            completionHandler([.banner, .sound])
        }
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let category = response.notification.request.content.categoryIdentifier
        if category == Self.categoryIdentifier,
           let token = response.notification.request.content.userInfo[Self.tokenUserInfoKey] as? String {
            let actionID = response.actionIdentifier
            if actionID == Self.approveActionIdentifier || actionID == Self.denyActionIdentifier {
                let approved = (actionID == Self.approveActionIdentifier)
                Task { @MainActor [weak self] in
                    self?.onNotificationDecision?(token, approved)
                }
            }
        }
        completionHandler()
    }
}
