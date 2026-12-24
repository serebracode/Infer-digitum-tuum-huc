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

    func sendTestNotification(language: AppLanguage) async -> String {
        guard let center else {
            return L10n.t(
                "Available only when launched from Inferro.app.",
                "Доступно только при запуске из Inferro.app.",
                lang: language
            )
        }

        let current = await center.notificationSettings()
        if current.authorizationStatus == .denied {
            return L10n.t(
                "Blocked in macOS System Settings → Notifications.",
                "Запрещено в Системных настройках macOS → Уведомления.",
                lang: language
            )
        }

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            guard granted else {
                return L10n.t(
                    "Permission not granted. Check System Settings → Notifications.",
                    "Разрешение не получено. Проверьте Системные настройки → Уведомления.",
                    lang: language
                )
            }
            let content = UNMutableNotificationContent()
            content.title = L10n.t(
                "Inferro: Notifications enabled",
                "Inferro: уведомления работают",
                lang: language
            )
            content.body = L10n.t(
                "You will be notified when 5-hour or weekly quota limits run low.",
                "Вы получите оповещение, когда 5-часовой или недельный лимит подойдёт к концу.",
                lang: language
            )
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "inferro.test.\(UUID().uuidString)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.2, repeats: false)
            )
            try await center.add(request)
            let updated = await center.notificationSettings()
            if updated.alertStyle == .none {
                return L10n.t(
                    "Sent to Notification Center (enable Banners in System Settings).",
                    "Отправлено в Центр уведомлений (включите «Баннеры» в Системных настройках).",
                    lang: language
                )
            }
            return L10n.t("Test notification sent.", "Тестовое уведомление отправлено.", lang: language)
        } catch {
            return L10n.t(
                "Notifications blocked by macOS — install Inferro.app in Applications and allow Notifications.",
                "Уведомления заблокированы macOS — перенесите Inferro.app в Программы и разрешите уведомления.",
                lang: language
            )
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
        completionHandler([.banner, .list, .sound])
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
