import Foundation
import QuotaCore
import UserNotifications

enum NotificationTestResult: Equatable, Sendable {
    case sent
    case openSystemSettings
    case unavailable
}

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

    func sendTestNotification(language: AppLanguage) async -> NotificationTestResult {
        guard let center else {
            return .unavailable
        }

        let current = await center.notificationSettings()
        if current.authorizationStatus == .denied {
            return .openSystemSettings
        }

        if current.authorizationStatus == .notDetermined {
            let authOutcome = await requestAuthorizationWithTimeout(center: center, seconds: 4)
            switch authOutcome {
            case .granted:
                break
            case .denied, .timedOut, .failed:
                return .openSystemSettings
            }
        }

        let refreshed = await center.notificationSettings()
        if refreshed.authorizationStatus == .denied || refreshed.alertStyle == .none {
            return .openSystemSettings
        }

        do {
            let content = UNMutableNotificationContent()
            content.title = "Inferro"
            content.body = L10n.t(
                "Notifications are enabled for 5-hour and weekly quota limits.",
                "Уведомления для 5-часовых и недельных лимитов включены.",
                lang: language
            )
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "inferro.test.\(UUID().uuidString)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.2, repeats: false)
            )
            try await center.add(request)
            return .sent
        } catch {
            return .openSystemSettings
        }
    }

    private enum AuthOutcome: Sendable {
        case granted
        case denied
        case timedOut
        case failed(String)
    }

    private final class AuthTimeoutBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<AuthOutcome, Never>?

        init(_ continuation: CheckedContinuation<AuthOutcome, Never>) {
            self.continuation = continuation
        }

        func finish(_ outcome: AuthOutcome) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(returning: outcome)
        }
    }

    private func requestAuthorizationWithTimeout(
        center: UNUserNotificationCenter,
        seconds: TimeInterval
    ) async -> AuthOutcome {
        await withCheckedContinuation { continuation in
            let box = AuthTimeoutBox(continuation)

            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) {
                box.finish(.timedOut)
            }

            center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error {
                    box.finish(.failed(error.localizedDescription))
                } else {
                    box.finish(granted ? .granted : .denied)
                }
            }
        }
    }

    func post(_ alerts: [QuotaAlert], language: AppLanguage, now: Date = Date()) {
        guard let center, !alerts.isEmpty else { return }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = Self.title(for: alert, language: language)
            content.body = Self.body(for: alert, language: language, now: now)
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: alert.id,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }

    func postUpdateAvailable(version: String, language: AppLanguage) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.t(
            "Inferro \(version) is available",
            "Доступна версия Inferro \(version)",
            lang: language
        )
        content.body = L10n.t(
            "Open the menu bar dropdown to download and verify the update.",
            "Откройте меню в строке меню, чтобы скачать и проверить обновление.",
            lang: language
        )
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "inferro.update.\(version)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    static func title(for alert: QuotaAlert, language: AppLanguage) -> String {
        switch language {
        case .en:
            let windowName = alert.category == .session
                ? "\(alert.quotaLabel) (5h)"
                : alert.quotaLabel
            switch alert.severity {
            case .low:
                return "\(alert.providerName): \(windowName) quota low"
            case .exhausted:
                return "\(alert.providerName): \(windowName) quota exhausted"
            }
        case .ru:
            let windowName = alert.category == .session
                ? "5-часовой лимит"
                : "недельный лимит"
            switch alert.severity {
            case .low:
                return "\(alert.providerName): \(windowName) подходит к концу"
            case .exhausted:
                return "\(alert.providerName): \(windowName) исчерпан"
            }
        }
    }

    static func body(for alert: QuotaAlert, language: AppLanguage, now: Date = Date()) -> String {
        let remaining = Int(alert.remainingPercent.rounded())
        let statusText: String
        switch language {
        case .en:
            statusText = alert.severity == .exhausted
                ? "0% remaining"
                : "\(remaining)% remaining"
        case .ru:
            statusText = alert.severity == .exhausted
                ? "Осталось 0%"
                : "Осталось \(remaining)%"
        }
        guard let resetsAt = alert.resetsAt else { return statusText }
        let interval = resetsAt.timeIntervalSince(now)
        guard interval > 60 else { return statusText }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: language == .ru ? "ru_RU" : "en_US_POSIX")
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = interval >= 86_400 ? [.day, .hour] : [.hour, .minute]
        if let relative = formatter.string(from: interval) {
            let prefix = L10n.t("resets in", "сброс через", lang: language)
            return "\(statusText) · \(prefix) \(relative)"
        }
        return statusText
    }
}
