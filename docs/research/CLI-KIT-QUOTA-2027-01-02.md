# cli-kit: сравнение источников квот с Inferro 1.0.6

02.01.2027. Статический анализ, без запуска чужого кода, чтения личных сессий или изменения действующего приложения. База Inferro 2a2891deceba077c22a3be379b684b56c10661fe; источник [cli-kit 1.83.0](https://github.com/benjilx/cli-kit/tree/821aa5bfe1da4734c4c679d6b01d7c1427d3ce40), MIT.

| | cli-kit | Inferro |
|---|---|---|
| Codex | xray.js: выбирает последнюю числовую папку год/месяц/день, последний JSONL по mtime, читает хвост до 1 MiB, ищет payload.rate_limits.primary/secondary с window_minutes<=300 | CodexUsageClient: GET wham/usage, независим от активной сессии; mapper раздельные session/weekly, Spark, reset credits; fetchedAt |
| Claude | statusline.js получает stdin JSON от Claude Code, пишет по изменению used и resets_at только 5h в локальный cache; xray читает cache | ClaudeUsageClient: GET OAuth usage; mapper five_hour, seven_day, Sonnet, Fable, reset grants |
| Antigravity | statusline.js принимает quota buckets от Antigravity CLI, выбирает самый заполненный; xray не имеет самостоятельного источника | существующий Antigravity CLI usage adapter и mapping |
| Другие | running/xray: процесс и CPU, без достоверной квоты. meter принимает предоставленные значения. | отдельные провайдеры/договоры и модели |

## Существенные ограничения

xrayLimit возвращает 100% при прошедшем resets_at, даже если исходный файл старый, новый лимит неизвестен или другой процесс расходует общий пул. Нет отметки времени наблюдения, проверки свежести, аккаунта, недельного окна, дополнительного пула, подтверждения фактического сброса. Последний файл может быть пустым/не содержать лимита, активная/desktop сессия может не распознаваться. Cache Claude создаётся без явного mode 0600/0700; не заменять настройку statusLine пользователя. В statuslineRead выбирается один наиболее исчерпанный bucket, а не S/W по отдельности. Источник не делает целевой сетевой запрос, но чтение каждого хвоста сессии раз в две секунды и опрос ps небесплатны; потребление CPU/RAM не замерялось.

## Решение

Не заменять текущие адаптеры или добавлять постоянный Node/Python runtime. Имеет смысл лишь исследовать свежий Codex token_count/rate_limits и statusline JSON Claude/Antigravity как опциональный read-only сигнал/диагностику, при отказе прямого API. Не считать его основной квотой: отдельный source, observed_at, account/pool/window, freshness, unknown/stale; старый сигнал после reset не превращать в 100%; отсутствующие поля не заполнять. Таймеры и состояние Inferro должны оставаться независимыми. Для доказательства выигрыша нужен ограниченный синтетический fixture suite (пустой/старый/частичный файл, несколько аккаунтов и пулов, смена дня, повреждённая строка, reset, перепутанные поля/единицы), потом согласованная read-only сверка реального свежего сигнала с существующим API и замер одинакового physical footprint/CPU/latency. Пока такой тест не реализован и изменения не установлены.

[Проверенный xray.js](https://github.com/benjilx/cli-kit/blob/821aa5bfe1da4734c4c679d6b01d7c1427d3ce40/xray.js), [statusline.js](https://github.com/benjilx/cli-kit/blob/821aa5bfe1da4734c4c679d6b01d7c1427d3ce40/statusline.js), [limits.js](https://github.com/benjilx/cli-kit/blob/821aa5bfe1da4734c4c679d6b01d7c1427d3ce40/limits.js).
