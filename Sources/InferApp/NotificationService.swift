import Foundation
import QuotaCore
import UserNotifications

/// Delivers local macOS notifications for low 5-hour and weekly quotas.
/// Safe to instantiate outside an `.app` bundle (no-op in CLI or bare binary runs).
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter?

    override init() {
        let isAppBundle = Bundle.main.bundleURL.pathExtension == "app"
            && Bundle.main.bundleIdentifier != nil
        self.center = isAppBundle ? UNUserNotificationCenter.current() : nil
        super.init()
        center?.delegate = self
    }

    var isAvailable: Bool { center != nil }

    func isAuthorizationDenied() async -> Bool {
        guard let center else { return false }
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .denied
    }

    func requestAuthorizationIfNeeded() {
        guard let center else { return }
        Task { @MainActor in
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    func sendTestNotification() {
        guard let center else { return }
        Task { @MainActor in
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Inferro: уведомления работают"
            content.body = "Вы получите оповещение, когда 5-часовой (S) или недельный (W) лимит подойдёт к концу."
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "inferro.test.\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }

    func post(_ alerts: [QuotaAlert], now: Date = Date()) {
        guard let center, !alerts.isEmpty else { return }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = Self.title(for: alert)
            content.body = Self.body(for: alert, now: now)
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: alert.id,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    static func title(for alert: QuotaAlert) -> String {
        let windowName = alert.category == .session
            ? "\(alert.quotaLabel) (5h)"
            : alert.quotaLabel
        switch alert.severity {
        case .low:
            return "\(alert.providerName): \(windowName) quota low"
        case .exhausted:
            return "\(alert.providerName): \(windowName) quota exhausted"
        }
    }

    static func body(for alert: QuotaAlert, now: Date = Date()) -> String {
        let remaining = Int(alert.remainingPercent.rounded())
        let statusText = alert.severity == .exhausted
            ? "0% remaining"
            : "\(remaining)% remaining"
        guard let resetsAt = alert.resetsAt else { return statusText }
        let interval = resetsAt.timeIntervalSince(now)
        guard interval > 60 else { return statusText }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = interval >= 86_400 ? [.day, .hour] : [.hour, .minute]
        if let relative = formatter.string(from: interval) {
            return "\(statusText) · resets in \(relative)"
        }
        return statusText
    }
}
