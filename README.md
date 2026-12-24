# Inferro (*Infer digitum tuum huc*)

**Русский:** [Руководство пользователя](docs/USER-GUIDE.md) · [Архитектура и разработка](docs/architecture.md)

**English:** [User Guide](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md)

*Infer digitum tuum huc* — «Поднеси сюда свой палец» (Ин. 20:27), отсылка к картине Караваджо «Неверие святого Фомы»: приложение показывает фактические лимиты подключённых AI-сервисов напрямую в строке меню macOS.

Локальный инструмент только для чтения квот. Без генерации запросов к моделям, собственного сервера, веб-панелей, графиков и телеметрии.

## Платформа и установка

- **Поддерживается и проверено локально:** macOS 14+ (`LSMinimumSystemVersion = 14.0`), Apple Silicon (`arm64`), локальная ad-hoc подпись.
- **Не заявляется:** сборка под Intel, Apple notarization и публичный релиз.
- **Установка из DMG:** откройте `dist/Inferro.dmg` и перетащите `Inferro.app` в `Applications`.
- **Локальная сборка из исходников:** см. [docs/architecture.md](docs/architecture.md) (`swift test -j 2`, `./scripts/build-app.sh`, `./scripts/build-dmg.sh`).

## Интерфейс и возможности

- **Три поверхности:** строка меню (`MenuBarIndicator`), выпадающее меню по клику (`QuotaMenu`) и окно «Настройки Inferro» (`ConnectionsWindow`).
- **Два режима строки меню:**
  - *Постоянно* (`alwaysExpanded`) — ряд выбранных провайдеров.
  - *Компактный* (`compactHover`) — вертикальная заполненная мандорла в покое; при наведении курсора блок расширяется в ряд провайдеров, по клику открывается полный список.
- **Чтение цифр:** системный шрифт с табличными цифрами. При двух лимитах в строке меню подписи `S`/`W` не выводятся: **верхнее число — 5-часовой лимит, нижнее — недельный**. Одиночный лимит выводится по вертикальному центру. В полном выпадающем списке показываются понятные подписи периодов («5 ч», «Неделя»).
- **Ошибки и устаревшие данные vs `0%`:** реальное исчерпание квоты отображается как `0%`. Сбой сети, недействительная авторизация или устаревший кэш (`stale`) показываются жёлтым треугольником предупреждения — неизвестное состояние никогда не подменяется `0%` или `100%`.
- **Автообнаружение и настройки:** автоматический поиск поддерживаемых локальных подключений, порядок провайдеров, раздельные переключатели «В списке» и «В строке», переключение «Остаток %» / «Расход %», интервал автообновления (5 / 10 / 15 / 30 мин), опциональный автозапуск (`SMAppService`, только при запуске из `Inferro.app`).
- **Обновление и уведомления:** ручное обновление (`⌘R`), отметка времени последнего успешного обновления в меню, системные уведомления macOS один раз за цикл сброса при достижении порога остатка (по умолчанию ≤ 20%) или `0%` (без ложных срабатываний на `stale`/ошибках).

## Приватность

Inferro читает только документированные локальные источники учётных данных и официальный CLI (`agy usage --json` для Antigravity). Приложение не отправляет промпты, не тратит кредиты, не создаёт и не изменяет ключи, не использует browser cookies, не хранит HTTP-кэш (stateless `.ephemeral` `URLSession`) и не записывает секреты в логи или JSON.

Подробности для пользователей — в [docs/USER-GUIDE.md](docs/USER-GUIDE.md). Архитектура, таблица 11 провайдеров, сборка, CLI и метрики памяти — в [docs/architecture.md](docs/architecture.md).

---

## English Summary

**Inferro** (*Infer digitum tuum huc*) is a local, read-only macOS menu bar quota monitor for AI services. No model generations, no local server, no web UI, no charts.

- **Verified platform:** macOS 14+, Apple Silicon (`arm64`), local ad-hoc signing (`dist/Inferro.dmg` → drag `Inferro.app` to `Applications`). Intel builds, notarization, and public distribution are not claimed.
- **UI:** two menu bar modes (always-expanded strip or compact vertical mandorla expanding on hover), full dropdown list on click with explicit period labels, and a native Settings window. Dual menu bar metrics omit `S`/`W` (top = 5-hour, bottom = weekly); single metrics are centered. Network/auth/stale states show a yellow warning triangle rather than `0%`/`100%`.
- **Docs:** [User Guide (EN)](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide (EN)](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md).

---

## Авторство и происхождение (Provenance)

- **Авторство и визуальные решения:** Денис Серебряков.
- **Исходный код адаптеров:** донор [AI Usage v0.7.0](https://github.com/burakgon/ai-usage-menubar/tree/v0.7.0), commit `8bb56860c05fddb0200d60d2e9c43ef33b3e67a2` (MIT). Исходная атрибуция (включая OpenUsage и CodexBar) сохранена в [LICENSE](LICENSE) и [NOTICE](NOTICE). Старые UI, ассеты, графики, Sparkle, sharing и CI не импортированы.
- **Иконка приложения (`Inferro.app`):** квадратный фрагмент картины Караваджо «Неверие святого Фомы» (*The Incredulity of Saint Thomas*, 1601–1602), источник — [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg) (**Public Domain Mark 1.0**), исходный файл: [Resources/Icons/Inferro-Caravaggio-square-1024.jpg](Resources/Icons/Inferro-Caravaggio-square-1024.jpg).
