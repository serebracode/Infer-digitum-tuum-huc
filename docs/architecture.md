# Архитектура и границы

## Engine

`QuotaCore` — самостоятельная Swift library. Внутренние провайдеры: Claude, Codex, Cursor, Antigravity, GitHub Copilot, Devin, Grok, Kiro, Z.ai/GLM, Command Code, Token Harbor (11). Не утверждать, что все подписки проверены на живых аккаунтах: есть адаптеры и локальные тесты; реальные квоты проверяются отдельно.

`QuotaEngine` (`@MainActor`) принимает набор идентификаторов провайдеров, автоматически определяет их наличие, обновляет и выдаёт нейтральные `ConnectionReading`. Состояния `connected`, `notDetected`, `signInRequired`, `stale`, `error`, `waiting`, `refreshing`, `disabled` разделены. `QuotaReading` сохраняет вид окна, исходный процент расхода, вычисляемый остаток, начало и сброс. Не подгонять метрики под пару 5h/weekly: дополнительные пулы должны остаться в данных. Время последней успешной выборки и ошибка не смешиваются. Обновление каждые пять минут, ручное обновление по запросу; не выполнять одновременно повторные циклы. Настройки выбора провайдеров хранятся в отдельном домене приложения.

Существующий Antigravity CLI 1.5.22+ авторизован самим пользователем. `AntigravityProvider` заменён на CLI-only адаптер, приватный Cloud Code OAuth и loopback-клиенты донора исключены из сборки. Остальные адаптеры перенесены из зафиксированной версии; штатная обработка обновления авторизации сохраняется там, где провайдер уже её реализовал. Перед релизом нужен отдельный аудит каждого источника учётных данных и обновления токенов. GLM использует существующий ключ Coding Plan через поддерживаемые источники; ничего секретного не входит в репозиторий.

## Front end

- `MenuBarIndicator` — нативный индикатор AppKit/CoreGraphics (`NSView.draw`, без постоянно живущего `NSHostingView`) с двумя режимами (`alwaysExpanded` — постоянный ряд провайдеров; `compactHover` — вертикальная заполненная мандорла, горизонтально расширяющаяся в ряд провайдеров при наведении без отдельного окна): системный шрифт с табличными цифрами, без `S`/`W` (верх — 5 часов, низ — неделя), одиночный лимит по центру, либо жёлтый треугольник при ошибке/сети/авторизации/stale.
- `QuotaMenu` — нативное выпадающее меню со строками провайдеров с понятными подписями периодов («5 ч», «Неделя»), датой/временем последнего успешного обновления, «Обновить», «Настройки…» и «Выход».
- `ConnectionsWindow` — нативное окно «Настройки Inferro» (SwiftUI `Form`, светлая/тёмная тема macOS): автообнаружение и статусы 11 провайдеров, порядок, независимые переключатели «В списке» и «В строке», уведомления по 5-часовым и недельным лимитам с порогом, режим остаток/расход, интервал автообновления и опциональный автозапуск (`SMAppService`).
- `AppController` — склейка, расписание и передача данных в `QuotaAlertTracker` / `NotificationService`, не рисует представление.
- `QuotaAlertTracker` (`QuotaCore`) + `NotificationService` (`InferApp`) — уведомления, когда пятичасовые (`.session`) и недельные (`.weekly`) лимиты подходят к концу (по умолчанию ≤ 20% остатка) или исчерпаны (0%). Дедупликация по циклу сброса, без ложных срабатываний на `stale`/ошибках.
- `QuotaPresentation` (`QuotaCore`) — чистая UI-независимая проекция `ConnectionReading` в состояния отображения (`dual`, `single`, `warning`, `loading`) с различением реального `0%` и ошибок.

Все модели передаются через нейтральный API. Для UI не нужно читать ключи, сетевые ответы, текстовые журналы или приватные данные.

## Provenance

Donor: `burakgon/ai-usage-menubar` v0.7.0 / `8bb56860c05fddb0200d60d2e9c43ef33b3e67a2`, MIT. Copied Providers, Models, Infrastructure, Store/Auth preferences and applicable tests. The original LICENSE and NOTICE (including upstream OpenUsage/CodexBar attributions) are retained. `docs/upstream-provider-contracts.md` records upstream contracts, not our promises; Antigravity has deliberately narrower integration. Original view code and assets are absent. Test files referring solely to the retired UI or the removed private Antigravity paths are not part of this target. Source copies are in `Sources/QuotaCore`. New work: public facade, CLI-only Antigravity adapter, native status/menu/settings shell, package, tests and build script. App icon artwork (`Resources/Icons/Inferro-Caravaggio-square-1024.jpg`, derived `Resources/Icons/Inferro.icns`): square crop of Caravaggio's *The Incredulity of Saint Thomas* (1601–1602), Wikimedia Commons (`https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg`, Public Domain Mark).

## Verification

Local only: `swift test -j 2`, `swift build -c release -j 2`, `Infer --json --providers codex,antigravity,zai`. CLI result does not prove GUI layout or other real accounts. `scripts/build-app.sh` packages the release into a separate `.app`, ad-hoc signed for local testing; `scripts/build-dmg.sh` prepares the local installer. Public notarized distribution is not authorized or done. No CI. Launch at login is optional and user-controlled; no replacement or removal of AI Usage or agent apps. The user owns visual decisions and acceptance.

## Performance checkpoint — 2026-12-24

На iMac M3 после фонового обновления квот physical footprint по `vmmap -summary` уменьшился с 19,9 МБ (пик 70,2 МБ) до 13,2 МБ (пик 13,9 МБ, аптайм 8:28; RSS 48 096 КБ, CPU 0%). Это замер в покое с закрытым меню/настройками, не гарантия потребления во всех сценариях. Успешные HTTP-обновления подтверждены; 154/154 локальных теста прошли, ad-hoc подпись и контрольная сумма DMG проверены.

Оптимизации: постоянно живущий индикатор рисуется напрямую через AppKit/CoreGraphics; меню и настройки создаются лениво, освобождаются при закрытии; общая ephemeral URLSession без кэша и cookies; кэширование шаблонных значков и форматтеров.

Открытые вопросы: однократное предупреждение AppKit `_NSDetectedLayoutRecursion` при запуске сохранилось после второй итерации (главный поток приложения ожидает событий, фоновые обновления работают). Нужен стек вызовов для локализации причины. Визуальная приёмка, hover/клик, светлая/тёмная тема и снимки реального интерфейса ещё не подтверждены: удалённая проверка AX/Screen Recording недоступна.
