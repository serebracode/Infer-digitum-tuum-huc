# Архитектура и границы

## Engine

`QuotaCore` — самостоятельная Swift library. Внутренние провайдеры: Claude, Codex, Cursor, Antigravity, GitHub Copilot, Devin, Grok, Kiro, Z.ai/GLM, Command Code, Token Harbor (11). Не утверждать, что все подписки проверены на живых аккаунтах: есть адаптеры и локальные тесты; реальные квоты проверяются отдельно.

`QuotaEngine` (`@MainActor`) принимает набор идентификаторов провайдеров, автоматически определяет их наличие, обновляет и выдаёт нейтральные `ConnectionReading`. Состояния `connected`, `notDetected`, `signInRequired`, `stale`, `error`, `waiting`, `refreshing`, `disabled` разделены. `QuotaReading` сохраняет вид окна, исходный процент расхода, вычисляемый остаток, начало и сброс. Не подгонять метрики под пару 5h/weekly: дополнительные пулы должны остаться в данных. Время последней успешной выборки и ошибка не смешиваются. Обновление каждые пять минут, ручное обновление по запросу; не выполнять одновременно повторные циклы. Настройки выбора провайдеров хранятся в отдельном домене приложения.

Существующий Antigravity CLI 1.5.22+ авторизован самим пользователем. `AntigravityProvider` заменён на CLI-only адаптер, приватный Cloud Code OAuth и loopback-клиенты донора исключены из сборки. Остальные адаптеры перенесены из зафиксированной версии; штатная обработка обновления авторизации сохраняется там, где провайдер уже её реализовал. Перед релизом нужен отдельный аудит каждого источника учётных данных и обновления токенов. GLM использует существующий ключ Coding Plan через поддерживаемые источники; ничего секретного не входит в репозиторий.

## Front end

- `MenuBarIndicator` — системный статусный элемент с временным текстом, без фирменной графики.
- `QuotaMenu` — временное нативное выпадающее меню с данными, обновлением и входом в подключения.
- `ConnectionsWindow` — системный каркас выбора 11 провайдеров и статусов автообнаружения. Если нет авторизации, в будущем показать конкретный способ штатного подключения. Не добавлять API-генерацию/покупки. Настоящее визуальное решение — по макетам Дениса.
- `AppController` — склейка и расписание, не рисует представление.

Все модели передаются через нейтральный API. Для UI не нужно читать ключи, сетевые ответы, текстовые журналы или приватные данные.

## Provenance

Donor: `burakgon/ai-usage-menubar` v0.7.0 / `8bb56860c05fddb0200d60d2e9c43ef33b3e67a2`, MIT. Copied Providers, Models, Infrastructure, Store/Auth preferences and applicable tests. The original LICENSE and NOTICE (including upstream OpenUsage/CodexBar attributions) are retained. `docs/upstream-provider-contracts.md` records upstream contracts, not our promises; Antigravity has deliberately narrower integration. Original view code and assets are absent. Test files referring solely to the retired UI or the removed private Antigravity paths are not part of this target. Source copies are in `Sources/QuotaCore`. New work: public facade, CLI-only Antigravity adapter, native status/menu/settings shell, package, tests and build script.

## Verification

Local only: `swift test -j 2`, `swift build -c release -j 2`, `Infer --json --providers codex,antigravity,zai`. CLI result does not prove GUI layout or other real accounts. `scripts/build-app.sh` packages the release into a separate `.app` with a unique bundle ID, ad-hoc signed for local testing; public notarized distribution is not authorized or done. No CI. No automatic launch-at-login, no replacement of AI Usage or agent apps. The user owns visual decisions and acceptance.
