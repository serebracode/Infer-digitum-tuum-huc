# Infer-digitum-tuum-huc — правила проекта

Работаем в `~/Developer/Infer-digitum-tuum-huc`, с общими локальными правилами владельца. Сначала читай README. По теме открывай только нужные разделы:

| Задача | Куда идти |
|---|---|
| Источники и лицензии | README, LICENSE, NOTICE, docs/architecture.md (Provenance) |
| Провайдеры/доступ/ошибки | Sources/QuotaCore/Providers, Infrastructure, docs/architecture.md (Engine) |
| Формат данных | Sources/QuotaCore/QuotaEngine.swift, Models, Store |
| Строка меню | Sources/InferApp/MenuBarIndicator.swift |
| Меню по нажатию | Sources/InferApp/QuotaMenu.swift |
| Настройки и подключения | Sources/InferApp/ConnectionsWindow.swift |
| Сборка и проверки | scripts/build-app.sh, Tests/QuotaCoreTests, docs/architecture.md (Verification) |

## Не нарушать границы
- Дизайн, типографику, иконки и визуальную иерархию определяет Денис. До его макетов держим только системный текстовый прототип; не добавляем оформление от себя.
- Движок не зависит от AppKit/SwiftUI. UI не читает авторизацию, сеть или сырые ответы провайдеров и не хранит ключи.
- Подключения обнаруживать автоматически из документированных локальных источников. Пользовательские API-ключи, введённые вручную в настройках Inferro, разрешается сохранять только в собственный элемент macOS Keychain; чужие ключи не перезаписывать и не переносить, секреты не раскрывать в логи, JSON, тесты, коммиты. Не внедрять browser cookies или неподдерживаемые обходы.
- Antigravity: только официальный `agy usage --json`. При ошибке показывать ошибку или устаревшие данные; не изобретать остаток.
- Не отправлять запросы на генерацию, не тратить кредиты и не приобретать сбросы лимитов. Отличать расход от остатка, разные пулы и время сброса. При падении сети не показывать неизвестное как 0%/100%.
- Проверять изменения локально, `swift test -j 2` и релизная сборка. GitHub Actions не использовать; не устанавливать новую сборку поверх рабочих приложений без запроса.
- **Правило релизов:** актуальная сборка публикуется в GitHub Releases (`dist/Inferro.dmg`). После каждого согласованного обновления приложения/интерфейса пересобрать `dist/Inferro.app` и `dist/Inferro.dmg`, запушить изменения в `main` и обновить последний GitHub Release (без истории ошибок в описании релиза).

<!-- silver-rules:begin v1.2 -->
## Silver Rules

- Start from the correct checkout, branch and working-tree status. Read the project instructions, README and `PROJECT_MAP.md` (or its existing architecture overview). Use targeted search to read only the entry points, implementation and tests relevant to the task. Avoid rereading the entire repository or history.
- Keep a concise project map of architecture, data flow, key modules, entry points, test/build commands and relevant documentation. Use relative paths; update it only when these change. Reuse an existing overview rather than duplicating it.
- One writer per checkout. Protect other people's work and use an isolated worktree for independent changes. Keep changes small, respect existing architecture and design, and do not rewrite unrelated code.
- Use the minimum sufficient model and context. Prefer deterministic local computation to repeated model calls; keep heavy workloads bounded, monitor resource usage, and stop if they interfere with ongoing work.
- Make hypotheses explicit, measure before optimizing, compare against a baseline and preserve reproducible test inputs. Treat mocks and static checks as such; never claim an unverified result.
- Run relevant tests through the actual entry point where possible. Check diffs and minimize dependencies. Inspect CI triggers and expected cost before pushing; avoid unnecessary builds and paid compute. Do not bypass required CI or protection.
- Do not expose secrets, credentials or private data. Use existing authorized access and the minimum necessary scope. Do not expand permissions, change network settings, publish, release or make destructive changes without authorization.
- Preserve human authorship and required third-party attribution. No agent self-attribution in source, documentation, commits or release notes. Do not change Git identity, rewrite history, force-push or bypass hooks.
- For handoffs include the exact branch/commit, goals, constraints, verified results, open issues and next step. Keep project-specific decisions in the project documentation. Report concise facts and blockers, not repeated context.

Project-specific requirements remain in effect. These rules do not replace them or grant additional permissions.
<!-- silver-rules:end -->
