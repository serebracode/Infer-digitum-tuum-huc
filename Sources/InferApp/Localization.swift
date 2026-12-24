import Foundation

/// User-selectable UI language (defaults to English).
enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case en
    case ru

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .en: "English"
        case .ru: "Русский"
        }
    }
}

/// Compact bilingual string table for all UI surfaces (English / Russian).
enum L10n {
    static func t(_ en: String, _ ru: String, lang: AppLanguage) -> String {
        lang == .ru ? ru : en
    }

    static func periodLabel(_ raw: String?, lang: AppLanguage) -> String? {
        guard let raw else { return nil }
        switch raw {
        case "5h": return t("5h", "5 ч", lang: lang)
        case "Weekly": return t("Weekly", "Неделя", lang: lang)
        default: return raw
        }
    }

    static func warningReason(_ raw: String, lang: AppLanguage) -> String {
        switch raw {
        case "Offline (stale)": return t("Offline (stale)", "Нет связи (устарело)", lang: lang)
        case "Sign in required": return t("Sign in required", "Нужен вход", lang: lang)
        case "Refresh error": return t("Refresh error", "Ошибка обновления", lang: lang)
        case "No quota data": return t("No quota data", "Нет данных квот", lang: lang)
        case "Unavailable": return t("Unavailable", "Недоступно", lang: lang)
        default: return raw
        }
    }

    static func cadenceTitle(_ cadence: RefreshCadence, lang: AppLanguage) -> String {
        switch cadence {
        case .fiveMinutes: t("5 min", "5 мин", lang: lang)
        case .tenMinutes: t("10 min", "10 мин", lang: lang)
        case .fifteenMinutes: t("15 min", "15 мин", lang: lang)
        case .thirtyMinutes: t("30 min", "30 мин", lang: lang)
        }
    }

    static func connectionStatus(_ connection: String, plan: String?, lang: AppLanguage) -> String {
        switch connection {
        case "connected":
            let base = t("Connected", "Подключён", lang: lang)
            if let plan, !plan.isEmpty {
                return "\(base) · \(plan)"
            }
            return base
        case "notDetected": return t("Not detected", "Не найден", lang: lang)
        case "signInRequired": return t("Sign in required", "Нужен вход", lang: lang)
        case "stale": return t("Offline (stale)", "Нет связи (устарело)", lang: lang)
        case "error": return t("Error", "Ошибка", lang: lang)
        case "refreshing": return t("Refreshing…", "Обновление…", lang: lang)
        case "waiting": return t("Waiting…", "Ожидание…", lang: lang)
        case "disabled": return t("Disabled", "Выключен", lang: lang)
        default: return connection
        }
    }
}
