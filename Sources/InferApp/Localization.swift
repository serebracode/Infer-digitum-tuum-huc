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

    /// Documented local setup instructions per provider (read-only; Inferro never stores API keys).
    static func providerSetupGuide(for id: String, lang: AppLanguage) -> String {
        switch id {
        case "claude":
            return t(
                "Sign in to Claude Code (`claude` in Terminal). Inferro reads the existing local Claude Code session automatically.",
                "Войдите в Claude Code (`claude` в Терминале). Inferro автоматически считывает локальную сессию Claude Code.",
                lang: lang
            )
        case "codex":
            return t(
                "Sign in to Codex CLI (`codex login`). Inferro reads `~/.codex` / `~/.config/codex` automatically.",
                "Войдите в Codex CLI (`codex login`). Inferro автоматически считывает `~/.codex` / `~/.config/codex`.",
                lang: lang
            )
        case "antigravity":
            return t(
                "Install Antigravity CLI 1.5.22+ and sign in (`agy login`). Inferro runs `agy usage --json` in read-only mode.",
                "Установите Antigravity CLI 1.5.22+ и войдите (`agy login`). Inferro вызывает `agy usage --json` только на чтение.",
                lang: lang
            )
        case "antigravity.claude":
            return t(
                "Uses the built-in Claude pool reported by Antigravity (`agy usage --json`). Sign in via `agy login`.",
                "Использует встроенный пул Claude из Antigravity (`agy usage --json`). Авторизация через `agy login`.",
                lang: lang
            )
        case "zai":
            return t(
                "Set `ZAI_API_KEY` in your shell or configure your Z.ai Coding Plan key in Claude Code / OpenCode settings. Inferro never stores keys.",
                "Задайте `ZAI_API_KEY` в окружении или укажите ключ Z.ai Coding Plan в настройках Claude Code / OpenCode. Inferro не хранит ключи.",
                lang: lang
            )
        case "cursor":
            return t(
                "Install and sign in to Cursor.app. Inferro reads local Cursor state automatically.",
                "Установите Cursor.app и войдите в аккаунт. Inferro автоматически считывает локальное состояние Cursor.",
                lang: lang
            )
        case "copilot":
            return t(
                "Sign in to GitHub Copilot in your editor or CLI (`~/.config/github-copilot`).",
                "Войдите в GitHub Copilot в редакторе или CLI (`~/.config/github-copilot`).",
                lang: lang
            )
        case "devin":
            return t(
                "Install and sign in to Devin (`~/.local/share/devin` or Devin.app).",
                "Установите Devin и войдите в аккаунт (`~/.local/share/devin` или Devin.app).",
                lang: lang
            )
        case "grok":
            return t(
                "Configure Grok CLI in `~/.grok` and sign in.",
                "Настройте Grok CLI в `~/.grok` и выполните вход.",
                lang: lang
            )
        case "kiro":
            return t(
                "Sign in to Kiro or `kiro-cli` (`~/.aws/sso/cache/kiro-auth-token.json`).",
                "Войдите в Kiro или `kiro-cli` (`~/.aws/sso/cache/kiro-auth-token.json`).",
                lang: lang
            )
        case "commandCode":
            return t(
                "Install and sign in to Command Code CLI (`~/.commandcode`).",
                "Установите Command Code CLI и выполните вход (`~/.commandcode`).",
                lang: lang
            )
        case "tokenHarbor":
            return t(
                "Configure your Token Harbor key in your local coding tool environment.",
                "Укажите ключ Token Harbor в локальном окружении вашего инструмента разработки.",
                lang: lang
            )
        default:
            return t(
                "Sign in to the provider's official local app or CLI; Inferro detects it automatically.",
                "Войдите в официальное приложение или CLI провайдера — Inferro обнаружит его автоматически.",
                lang: lang
            )
        }
    }
}
