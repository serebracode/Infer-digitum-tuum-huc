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

- **Три нативные поверхности:** строка меню (`MenuBarIndicator`), выпадающий список по клику (`QuotaMenu`) и окно «Настройки Inferro» (`ConnectionsWindow`) с поддержкой светлой и тёмной тем macOS.
- **Два режима строки меню:**
  - **Постоянно** — ряд выбранных провайдеров с нативными монохромными логотипами (18 pt) и левым выравниванием цифр (верхнее число — 5 часов, нижнее — неделя; знак `%` настраивается). Одиночный лимит отображается в одну строку по центру.
  - **Компактный** — в покое видна только вертикальная мандорла; при наведении курсора блок расширяется горизонтально в ряд провайдеров, по клику открывается полный список.
- **Встроенный пул Claude в Antigravity:** если Antigravity возвращает пул Claude (`claudePool` / `claudePoolWeekly`), он отображается отдельным пунктом **Claude (Antigravity)** со своим логотипом и настраивается независимо.
- **Честные статусы:** реальное исчерпание отображается как `0%`; ошибка сети, истёкшая авторизация или `stale` показываются жёлтым треугольником предупреждения.
- **Гибкие настройки (3 вкладки — General, Providers, About):** автообнаружение локальных подключений (в списке только найденные сервисы + нативное добавление `+ Add…` и удаление `−`), порядок провайдеров (перетаскивание и стрелки `↑`/`↓`), переключение знака `%`, режим «Remaining / Used», интервал автообновления (5–30 мин), опциональный автозапуск (`SMAppService`). Интерфейс приложения на английском языке.
- **Уведомления macOS:** отдельные оповещения для 5-часовых (`S`) и недельных (`W`) лимитов при снижении остатка до порога (по умолчанию ≤ 20%) или до `0%`, один раз за цикл сброса.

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

- **Two menu bar modes:** *Always expanded* strip with native-sized (18 pt) monochrome brand logos and left-aligned stacked figures (top = 5-hour, bottom = weekly, optional `%` sign), or *Compact* vertical mandorla that expands inline on hover. Clicking opens the full dropdown list with bold percentage values and inline last-updated timestamp on the **Refresh** row.
- **Antigravity built-in Claude pool:** automatically surfaced as a separate **Claude (Antigravity)** entry with its own `S`/`W` limits and independent ordering/visibility.
- **Honest error states:** genuine exhaustion renders as `0%`; network, auth, or `stale` states show a yellow warning triangle rather than `0%` or `100%`.
- **Native 3-tab Settings (General, Providers, About) & alerts:** auto-detects installed tools (only active providers appear; add/remove others via native `+` / `−`), drag-and-drop and arrow reordering, optional `%` sign, Remaining/Used mode, 5–30 min refresh cadence, optional Launch at Login (`SMAppService`), and per-cycle macOS notifications for low 5-hour and weekly quotas.
- **Documentation:** [User Guide (EN)](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide (EN)](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md).

---

## Авторство и происхождение (Provenance)

- **Авторство и визуальные решения:** Денис Серебряков.
- **Адаптеры и монохромные SVG-логотипы провайдеров:** донор [AI Usage v0.7.0](https://github.com/burakgon/ai-usage-menubar/tree/v0.7.0), commit `8bb56860c05fddb0200d60d2e9c43ef33b3e67a2` (MIT). Исходная атрибуция (включая OpenUsage и CodexBar) сохранена в [LICENSE](LICENSE) и [NOTICE](NOTICE). Старые UI, графики, Sparkle, sharing и CI не импортированы.
- **Иконка приложения (`Inferro.app`):** квадратный фрагмент картины Караваджо «Неверие святого Фомы» (*The Incredulity of Saint Thomas*, 1601–1602), источник — [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg) (**Public Domain Mark 1.0**), исходный файл: [Resources/Icons/Inferro-Caravaggio-square-1024.jpg](Resources/Icons/Inferro-Caravaggio-square-1024.jpg).
