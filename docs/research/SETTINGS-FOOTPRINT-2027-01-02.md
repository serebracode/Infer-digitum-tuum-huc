# Inferro — изолированный A/B Settings 02.01.2027

## Метод

На Apple Silicon/macOS 26.4 собраны два независимых release CLI из одного [фикстурного исходника](../../experiments/settings-footprint/SettingsFootprint.swift). Они создают одинаковый функциональный набор фиктивных General controls (три секции, выбор языка, radio, checkbox, switch, кнопки, порог), но не используют реальный Inferro, провайдеры, настройки, ключи или сеть. Размер окна обеих реализаций 500×520, пустой native toolbar, layout и одинаковое bitmap offscreen render. Оба CLI запрашивают `.prohibited` activation policy; нет `activate`, `makeKey`, `orderFront`, `NSApp.run`, UI-автоматизации и экранных снимков. Окно создаётся и закрывается пять раз; метрики текущего процесса через `task_info(TASK_VM_INFO)`, phys_footprint и resident_size. Три независимых запуска каждой реализации, чередование порядка; первые шесть запусков завершились с кодом 0, пустым stderr. Дополнительная попытка строгого runtime assertion на activation policy/isActive завершилась trap до выдачи метрик; она не включена в данные. Фокус в измеренных запусках независимо не инструментирован, намеренного обращения к активному GUI не было.

## Результат

Медианы physical footprint (MiB = bytes/1048576), n=3 для каждой колонки. Сырые обезличенные данные: [CSV](../../experiments/settings-footprint/results-2027-01-02.csv).

| Stage | AppKit | SwiftUI | Delta (AppKit less) |
| --- | ---: | ---: | ---: |
| Baseline | 4.47 | 4.50 | 0.03 |
| Open 1 | 23.55 | 28.28 | 4.73 (16.7%) |
| Close 1 | 21.88 | 25.22 | 3.34 (13.3%) |
| Open 5 | 24.20 | 28.80 | 4.59 (16.0%) |
| Close 5 | 22.33 | 25.55 | 3.22 (12.6%) |
| Final | 22.33 | 25.55 | 3.22 (12.6%) |

После пятого закрытия AppKit 22.22–22.34 MiB, SwiftUI 25.52–25.64 MiB. Обе реализации сохраняют системные кэши после закрытия, однако AppKit в этом сценарии сохраняет примерно на 3.2 MiB меньше. Условия отражают загрузку базовых macOS UI frameworks плюс небольшую форму, не точное воспроизведение дизайна окна Inferro. Нет настоящего UI-теста, ресурсов About, списка/настроек провайдеров, фоновых задач, сетевого ядра и многочасового замера. **Нет доказательства достижения <20 MiB в Inferro**: даже AppKit-фикстура после закрытия >22 MiB, а реальный 1.0.6 при прежнем измерении занимал 39.6–39.7 MiB. Дельту отдельного теста нельзя просто вычитать из реального процесса.

## Воспроизведение

```sh
work=$(mktemp -d)
xcrun swiftc -O -parse-as-library experiments/settings-footprint/SettingsFootprint.swift -o "$work/appkit"
xcrun swiftc -O -parse-as-library -D SWIFT_UI experiments/settings-footprint/SettingsFootprint.swift -o "$work/swiftui"
"$work/appkit"    # implementation, stage, phys_footprint bytes, resident_size bytes
"$work/swiftui"
```

Не запускать параллельно с чувствительной работой на машине. Измерять свежим процессом, при фиксированных условиях. Не относить размер RSS, размер файла и временные пик/кэши к одной метрике.

## Что именно потребуется для полноценного AppKit-only Settings

- `ConnectionsWindow.swift` (1426 строк) уже содержит native `NSWindow`, `NSToolbar`, resize/navigation и точки освобождения. Сохранить публичный контракт `show/update`, закрытие окна, выбор вкладки, минимальные размеры, восстановление последней вкладки, callbacks `ProviderSetupActions`. Меняется `NSHostingController`/`SettingsRootView`, а не `AppController`/`QuotaCore`.
- General — grouped form с локализованными контролами, AppStore bundle/autostart/notification permission, update check и обратной связью асинхронных действий. Нативные `NSStackView`/`NSGridView`, `NSBox`, `NSPopUpButton`, `NSSwitch`, `NSButton`; сохранять системный appearance, порядок, размеры, accessibility и действия.
- Providers — статус/иконки, reorder/move через drag and drop, включение в меню, configure/remove, список доступных. Отдельная native view/controller с `NSTableView` или оригинальной композиционной сеткой. Не менять логику `QuotaPresentation`, `InferSettingsStore`, порядок/pool alias и выбор отображения.
- Provider detail — source manual/auto, Keychain callbacks, endpoint presets, `NSSecureTextField` без вывода ключа, feedback/probe/cancel/add/done. Сохранить точное правило сохранения/очистки, права и асинхронную отмену; нельзя заменять это упрощённой формой, теряя безопасность и возможности.
- About — точная типографика EBGaramond и old-style цифры, тот же JPEG/источник, hover/градиент/обводка Star/Share, `NSSharingServicePicker`, status GitHub. Assets остаются ленивыми. Не менять дизайн ради экономии памяти.
- Удаление остаточных SwiftUI зависимостей: `ProviderIcons.swift` import SwiftUI и `ProviderIconView`/`ProviderWarningIcon`, используемые Settings. Нативный загрузчик NSImage/CGImage уже используется в меню; сохранить его. В остальном QuotaCore не зависит от SwiftUI. Не переносить TLS/Keychain в Blood.
- Потребуется feature parity fixture + визуальная проверка Light/Dark, локализации, размеров и accessibility, затем реальный release A/B с одинаковыми данными и конфигурацией. Отдельно cold, после одной/пяти Settings операций и длительного idle. Полный rewrite только при подтверждённой выгоде, а не для 3.2 MiB синтетики.

Альтернативная архитектура: выделить Settings в **отдельный процесс по запросу**, который завершается после закрытия окна (тогда его SwiftUI кэши не остаются в процессе меню). Теоретически это лучше изолирует runtime, сохраняет форму/дизайн, но усложняет доступ к состоянию провайдеров/уведомлениям/автозапуску и добавляет startup + пиковую память двух процессов при открытом окне. Нужен ограниченный authenticated IPC, никакой пересылки секретов/сырых ответов, безопасное владение Keychain, смена настроек/закрытие/ошибки, отдельный threat model. Не реализовывалось; выигрыш не измерен. Не имеет смысла запускать второй постоянно работающий процесс.

Исходный runtime Inferro, установка, main и Releases не изменялись. Это изолированный эксперимент, а не готовая замена Settings.
