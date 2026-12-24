# Inferro (*Infer digitum tuum huc*)

**Русский:** [Руководство пользователя](docs/USER-GUIDE.md) · [Архитектура и разработка](docs/architecture.md) · [Релизы](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest)

**English:** [User Guide](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md) · [Releases](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest)

*Infer digitum tuum huc* — «Поднеси сюда свой палец» (Ин. 20:27), отсылка к картине Караваджо «Неверие святого Фомы»: приложение показывает фактические лимиты подключённых AI-сервисов напрямую в строке меню macOS.

Компактный локальный монитор квот только для чтения. Без генерации запросов к моделям, собственного сервера, веб-панелей, графиков и телеметрии.

## Установка (macOS 14+, Apple Silicon)

- **Готовая сборка:** скачайте `Inferro.dmg` со страницы [последнего релиза](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest), откройте образ и перетащите `Inferro.app` в `Applications`.
- **Подпись и платформа:** локальная ad-hoc подпись, собрано и проверено на Apple Silicon (`arm64`, macOS 14+). Сборки под Intel и Apple notarization не заявляются.
- **Сборка из исходников:** `swift test -j 2`, `./scripts/build-app.sh`, `./scripts/build-dmg.sh` (подробности в [docs/architecture.md](docs/architecture.md)).

## Возможности

- **Три нативные поверхности:** строка меню (`MenuBarIndicator`), выпадающий список по клику (`QuotaMenu`) и окно «Настройки» (`ConnectionsWindow`) с поддержкой светлой и тёмной тем macOS и переключением языка (**English / Русский**).
- **Минимальный расход ресурсов:** строка меню и выпадающий список отрисовываются на чистом AppKit/CoreGraphics без SwiftUI, окно настроек полностью освобождается при закрытии. В покое на Apple Silicon (macOS 26) приложение занимает **~15 МБ** физической памяти (`phys_footprint`), **0% CPU** и не имеет утечек.
- **Два режима строки меню:**
  - **Развёрнутый** — ряд выбранных провайдеров с нативными монохромными логотипами (21 pt) и левым выравниванием цифр (верхнее число — 5 часов, нижнее — неделя; знак `%` настраивается). Одиночный лимит отображается в одну строку по центру. При наведении подсказка показывает время последнего обновления.
  - **Компактный** — в покое видна только вертикальная мандорла; при наведении курсора блок расширяется горизонтально в ряд провайдеров, по клику открывается полный список.
- **Выпадающий список:** карточка провайдеров с выровненными колонками `5h` и `7d`, некликабельная строка статуса «Обновлено HH:mm», «Настройки…» и «Выход» (без перехвата глобальных или локальных горячих клавиш).
- **Встроенный пул Claude в Antigravity:** если Antigravity возвращает пул Claude (`claudePool` / `claudePoolWeekly`), он отображается отдельным пунктом **Claude Antigravity** (с серым именем родителя) и настраивается независимо.
- **Честные статусы:** реальное исчерпание отображается как `0%`; ошибка сети, истёкшая авторизация или `stale` показываются жёлтым треугольником предупреждения.
- **Гибкие настройки (3 вкладки — Общие, Провайдеры, О программе):** автообнаружение локальных подключений (в списке только найденные сервисы + добавление/настройка внутри окна с опциональным хранением ключей в macOS Keychain), порядок провайдеров перетаскиванием, переключение знака `%` в строке меню, режим «Остаток / Расход», интервал автообновления (5–30 мин), опциональный автозапуск (`SMAppService`) и проверка обновлений по GitHub Releases.
- **Уведомления macOS:** отдельные оповещения на языке приложения для 5-часовых и недельных лимитов при снижении остатка до порога (по умолчанию ≤ 20%) или до `0%`, один раз за цикл сброса.

## Приватность

Inferro читает только документированные локальные источники учётных данных и официальный CLI (`agy usage --json` для Antigravity). Приложение не отправляет промпты, не расходует кредиты, не создаёт и не изменяет ключи, не использует browser cookies, не хранит HTTP-кэш (`.ephemeral` `URLSession`) и не записывает секреты в логи или JSON.

---

## English

**Inferro** (*Infer digitum tuum huc*) is a local, read-only macOS menu bar quota monitor for AI services. No model generations, no local server, no web UI, no charts, and no telemetry.

### Installation (macOS 14+, Apple Silicon)

- **Prebuilt DMG:** download `Inferro.dmg` from the [latest release](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest), open it, and drag `Inferro.app` to `Applications`.
- **Platform & signing:** built and verified on Apple Silicon (`arm64`, macOS 14+) with local ad-hoc signing. Intel builds and Apple notarization are not claimed.
- **Build from source:** `swift test -j 2`, `./scripts/build-app.sh`, `./scripts/build-dmg.sh` (see [docs/architecture.en.md](docs/architecture.en.md)).

### Highlights

- **Minimal memory footprint:** pure AppKit/CoreGraphics menu bar strip and dropdown (zero SwiftUI overhead at rest), with the Settings window released on close. Uses **~15 MB** physical memory (`phys_footprint`), **0% CPU**, and zero leaks at rest on Apple Silicon.
- **Two menu bar modes:** *Expanded* strip with native-sized (21 pt) monochrome brand logos and left-aligned stacked figures (top = 5-hour, bottom = weekly, optional `%` sign), or *Compact* vertical mandorla that expands inline on hover. Hovering shows the last-updated timestamp in the tooltip; clicking opens the full dropdown with aligned `5h` / `7d` columns and non-interactive last-updated status.
- **Antigravity built-in Claude pool:** automatically surfaced as a separate **Claude Antigravity** entry (with gray parent label) and independent ordering/visibility.
- **Honest error states:** genuine exhaustion renders as `0%`; network, auth, or `stale` states show a yellow warning triangle rather than `0%` or `100%`.
- **Native 3-tab Settings (General, Providers, About) & alerts:** English / Russian UI, auto-detects installed tools (only active providers appear; add/configure others inline with optional macOS Keychain API key storage), drag-and-drop reordering, optional `%` sign in menu bar, Remaining/Used mode, 5–30 min auto-refresh, optional Launch at Login (`SMAppService`), GitHub Releases update checker, and localized per-cycle macOS notifications for low 5-hour and weekly quotas.
- **Documentation:** [User Guide (EN)](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide (EN)](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md).

---

## Авторство и происхождение (Provenance)

- **Авторство и визуальные решения:** Денис Серебряков.
- **Адаптеры и монохромные SVG-логотипы провайдеров:** донор [AI Usage v0.7.0](https://github.com/burakgon/ai-usage-menubar/tree/v0.7.0), commit `8bb56860c05fddb0200d60d2e9c43ef33b3e67a2` (MIT). Исходная атрибуция (включая OpenUsage и CodexBar) сохранена в [LICENSE](LICENSE) и [NOTICE](NOTICE). Старые UI, графики, Sparkle, sharing и CI не импортированы.
- **Иконка приложения (`Inferro.app`):** квадратный фрагмент картины Караваджо «Неверие святого Фомы» (*The Incredulity of Saint Thomas*, 1601–1602), источник — [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg) (**Public Domain Mark 1.0**), исходный файл: [Resources/Icons/Inferro-Caravaggio-square-1024.jpg](Resources/Icons/Inferro-Caravaggio-square-1024.jpg).
