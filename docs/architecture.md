# Архитектура и документация разработчика

[English version](architecture.en.md) · [README](../README.md) · [Руководство пользователя](USER-GUIDE.md) · [Контракты провайдеров (upstream)](upstream-provider-contracts.md)

## Карта архитектуры

Проект состоит из двух модулей Swift 6 (`Package.swift`, `.macOS(.v14)`):

### `QuotaCore` (библиотека, без зависимостей от AppKit/SwiftUI)
- `QuotaEngine` (`@MainActor`) — публичный фасад: принимает набор ID провайдеров, запускает обновление и возвращает нейтральные `ConnectionReading` и `QuotaReading` (без секретов, сырых HTTP-ответов и сетевых логов). Состояния `connected`, `notDetected`, `signInRequired`, `stale`, `error`, `waiting`, `refreshing`, `disabled` строго разделены; время последней успешной выборки не смешивается с ошибкой.
- `UsageStore` — дедупликация параллельных циклов, хранение последних успешных снимков.
- `AdaptiveRefreshSchedule` — отдельный срок для каждого реального провайдера, общий для обоих пулов Antigravity. Codex, Antigravity и Z.ai: минимум 120 секунд при изменении расхода или остатке менее 20%, иначе 300 секунд. У Claude Code прежний минимум 900 секунд, у остальных провайдеров — 300. Открытие меню может приблизить запрос только до этого минимума. Сетевые ошибки, ошибки входа и прочие ошибки без ограничения частоты повторяются через минимум провайдера. Экспоненциальная задержка применяется только при подтверждённом rate limit; срок повторного запроса провайдера соблюдается всегда. Необнаруженные источники проверяются через 900 секунд. Это консервативные параметры клиента, а не гарантированные ограничения внешних API.
- `QuotaPresentation` — чистая UI-независимая проекция в `ProviderDisplayItem` (`dual`, `single`, `warning`, `loading`), расчёт горизонтальной геометрии `MenuBarStripLayout` и машина состояний наведения `MenuBarExpansionLogic`.
- `QuotaAlertTracker` — отслеживание порогов 5-часовых (`.session`) и недельных (`.weekly`) лимитов (по умолчанию ≤ 20% остатка и `0%`), дедупликация по циклу сброса, защита от ложных срабатываний на `stale`/ошибках.
- `Infrastructure/HTTPClient.swift` — единая общая stateless `URLSession` (`.ephemeral`, `urlCache = nil`, `httpCookieStorage = nil`, `httpShouldSetCookies = false`) для всех адаптеров.
- `Infrastructure/ProcessRunner.swift` — ограниченный по времени запуск локальных CLI-подпроцессов.

### `InferApp` (macOS-приложение, бинарь `Infer`, бандл `Inferro.app`)
- Идентификатор бандла: `com.serebracode.infer`, `CFBundleExecutable = Infer`, `LSUIElement = true`, `NSApplication.setActivationPolicy(.accessory)`.
- `MenuBarIndicator.swift` + `ProviderIconDrawing.swift` — нативный AppKit/CoreGraphics индикатор (`NSView.draw(_:)`), без `SwiftUI` и `NSHostingView` в покое; рисует мандорлу, 11 монохромных иконок провайдеров, табличные системные цифры и warning-треугольник, обрабатывает hover-раскрытие и клик.
- `QuotaMenu.swift` — ленивое нативное `NSMenu`: строки `NSHostingView` создаются в `menuWillOpen(_:)` и освобождаются в `menuDidClose(_:)`.
- `ConnectionsWindow.swift` — ленивое окно «Настройки Inferro» (SwiftUI `Form`): освобождается в `windowWillClose(_:)` с сохранением `lastFrame`.
- `AppController.swift` — связка движка, таймера автообновления, `QuotaAlertTracker`, `NotificationService` (`UNUserNotificationCenter`) и поверхностей UI.
- `AppSettings.swift` — `InferSettingsStore` (`UserDefaults` в домене приложения) и опциональный автозапуск (`SMAppService`).
- `Entry.swift` — точка входа GUI и read-only CLI (`--json`).

## 11 провайдеров и статус проверки

Подробные внешние контракты (как в upstream AI Usage / OpenUsage) зафиксированы в [upstream-provider-contracts.md](upstream-provider-contracts.md). Не утверждается, что все 11 подписок проверены на живых аккаунтах:

| ID | Провайдер | Источник данных | Статус проверки |
|---|---|---|---|
| `claude` | Claude Code | Keychain / локальные файлы учётных данных + OAuth usage | Модульные и фикстурные тесты |
| `codex` | Codex | Локальный `auth.json` / Keychain + usage endpoint | Модульные/фикстурные тесты + локальный CLI-прогон |
| `cursor` | Cursor | Локальные данные клиента | Модульные и фикстурные тесты |
| `antigravity` | Antigravity | **Только официальный CLI `agy usage --json` (1.5.22+)**; приватный Cloud Code OAuth и loopback-клиенты донора удалены | Модульные/фикстурные тесты + локальный CLI-прогон |
| `copilot` | GitHub Copilot | Локальные данные клиента / Keychain | Модульные и фикстурные тесты |
| `devin` | Devin | Локальные учётные данные | Модульные и фикстурные тесты |
| `grok` | Grok | Локальные учётные данные | Модульные и фикстурные тесты |
| `kiro` | Kiro | Локальные учётные данные | Модульные и фикстурные тесты |
| `zai` | Z.ai / GLM | Ключ Coding Plan из поддерживаемых локальных источников | Модульные/фикстурные тесты + локальный CLI-прогон |
| `commandCode` | Command Code | Локальные данные клиента | Модульные и фикстурные тесты |
| `tokenHarbor` | Token Harbor | Локальные данные клиента | Модульные и фикстурные тесты |

Перед публичным релизом требуется отдельный аудит каждого источника учётных данных и механизма обновления токенов.

## Сборка, тесты и read-only CLI

Все проверки выполняются локально на Apple Silicon (`arm64`, macOS 14+), один тяжёлый процесс за раз, без GitHub Actions:

```sh
# 1. Локальные модульные тесты (154/154 passed)
swift test -j 2

# 2. Релизная сборка бандла dist/Inferro.app (ad-hoc подпись, иконка Resources/Icons/Inferro.icns)
./scripts/build-app.sh

# 3. Сборка установочного образа dist/Inferro.dmg (UDZO, /Applications, .VolumeIcon.icns, hdiutil verify)
./scripts/build-dmg.sh

# 4. Read-only проверка квот из CLI (не запускает генерацию)
.build/release/Infer --json --providers codex,antigravity,zai
```

Коды возврата CLI `--json`: `0` — все запрошенные провайдеры `connected`; `2` — неизвестный ID провайдера; `3` — хотя бы один провайдер не подключён (`signInRequired`, `error`, `stale` и т. д.), без подмены ошибки на `0%`/`100%`.

## Метрики памяти (Apple Silicon, macOS)

Замеры `footprint` / `vmmap` на локальном процессе `Inferro.app` (до и после перехода на нативный AppKit `MenuBarIndicator`, ленивые `QuotaMenu`/`ConnectionsWindow` и общую stateless `URLSession`):

| Метрика | До (SwiftUI `NSHostingView` в строке меню, 11 `URLSession`) | После (нативный AppKit-индикатор, аптайм `8:28`) |
|---|---|---|
| Physical footprint | `19.9 МБ` | **`13.2 МБ`** |
| Peak (`phys_footprint_peak`) | `70.2 МБ` | **`13.9 МБ`** |

Дополнительный замер 02.01.2027: 1.0.6 (7), аптайм 11 ч 24 мин, physical footprint 39,6–39,7 MiB, lifetime peak 99,9 MiB, CPU 0,0% в момент измерения. Это не контролируемое A/B и не доказательство утечек или их отсутствия. [Аудит и план следующего эксперимента](research/MEMORY-AUDIT-2027-01-02.md).

## Открытые ограничения и что не проверено

- **Визуальная приёмка (visual acceptance):** живая визуальная проверка всех состояний интерфейса (светлая/тёмная тема, мандорла, иконки, hover-раскрытие, выпадающее меню, окно настроек, иконка в Finder/Dock) не считается завершённой в автоматизированной среде и остаётся открытой за владельцем.
- **Предупреждение AppKit `_NSDetectedLayoutRecursion`:** подтверждено и в свежих логах AppKit-only `MenuBarIndicator` (один раз при запуске). Нужен стек вызовов для локализации причины. Главный поток ожидает событий, фоновые обновления квот успешны; реакция интерфейса на реальные клики остаётся непроверенной.
- **Дистрибуция:** сборка под Intel, Apple notarization, публичный релиз и CI/GitHub Actions не выполнялись и не заявляются.

## Происхождение (Provenance)

- **Донор адаптеров:** `burakgon/ai-usage-menubar` v0.7.0 (`8bb56860c05fddb0200d60d2e9c43ef33b3e67a2`), MIT. Исходные [LICENSE](../LICENSE) и [NOTICE](../NOTICE) (включая атрибуцию OpenUsage и CodexBar) сохранены.
- **Иконка приложения:** [Resources/Icons/Inferro-Caravaggio-square-1024.jpg](../Resources/Icons/Inferro-Caravaggio-square-1024.jpg) и производный [Resources/Icons/Inferro.icns](../Resources/Icons/Inferro.icns) — квадратный фрагмент картины Караваджо *The Incredulity of Saint Thomas* (1601–1602), [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg), **Public Domain Mark 1.0**.
