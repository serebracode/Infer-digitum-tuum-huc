import AppKit
import QuotaCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = InferSettingsStore()
    private let indicator = MenuBarIndicator()
    private let quotaMenu = QuotaMenu()
    private let connections = ConnectionsWindow()
    private let notifications = NotificationService()
    private let updateChecker = UpdateChecker()
    private lazy var engine = QuotaEngine(
        enabledIDs: settings.discoveryEngineProviderIDs,
        persistReadings: true
    )
    private lazy var alertTracker = QuotaAlertTracker(state: settings.loadAlertState())
    private var refreshTask: Task<Void, Never>?
    private var timer: Timer?
    private var notificationsDenied = false
    private var latestUpdateResult: UpdateCheckResult?
    private var showUpdateResult = false
    private var isCheckingUpdates = false
    private var isDownloadingUpdate = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        quotaMenu.menu.delegate = self
        indicator.item.menu = quotaMenu.menu
        if settings.alertSettings.isAnyEnabled {
            notifications.requestAuthorizationIfNeeded()
        }
        refreshNotificationPermissionStatus()
        render(engine.readings)
        refreshAction()
        if UpdateChecker.shouldRunAutomaticCheck(
            enabled: settings.automaticUpdatesEnabled,
            lastCheckedAt: settings.lastUpdateCheckAt
        ) {
            Task { [weak self] in
                await self?.checkForUpdates(isAutomatic: true)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        refreshTask?.cancel()
        indicator.invalidate()
    }

    private func refreshAction(interactive: Bool = false) {
        guard refreshTask == nil else { return }
        guard engine.hasDueRefresh(interactive: interactive) else {
            scheduleRefreshTimer()
            return
        }
        timer?.invalidate()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let rows = await engine.refreshDue(interactive: interactive)
            guard !Task.isCancelled else { return }
            let expanded = QuotaPresentation.expandedReadings(from: rows)
            settings.syncDetectedProviders(from: expanded)
            engine.setEnabledIDs(settings.discoveryEngineProviderIDs)
            evaluateAlerts(rows)
            refreshTask = nil
            render(engine.readings, isRefreshing: false)
            if UpdateChecker.shouldRunAutomaticCheck(
                enabled: settings.automaticUpdatesEnabled,
                lastCheckedAt: settings.lastUpdateCheckAt
            ) {
                Task { [weak self] in
                    await self?.checkForUpdates(isAutomatic: true)
                }
            }
            scheduleRefreshTimer()
        }
    }

    @objc func showConnections() {
        settings.refreshLaunchAtLoginStatus()
        refreshNotificationPermissionStatus()
        connections.show(
            rows: expandedReadings(from: engine.readings),
            settings: settings,
            notificationsDenied: notificationsDenied,
            providerSetupActions: ProviderSetupActions(
                setupSpec: { [weak self] id in
                    self?.engine.setupSpec(for: id) ?? ProviderSetupSpec.make(for: id)
                },
                saveCredentials: { [weak self] id, apiKey, endpoint in
                    try self?.engine.saveManualCredentials(for: id, apiKey: apiKey, endpointURL: endpoint)
                },
                clearCredentials: { [weak self] id in
                    self?.engine.clearManualCredentials(for: id)
                },
                probeProvider: { [weak self] id in
                    guard let self else { return nil }
                    return await engine.probeProvider(id)
                }
            ),
            onCheckNow: { [weak self] in
                Task { await self?.checkForUpdates(isAutomatic: false) }
            },
            onTestNotification: { [weak self] in
                guard let self else { return .unavailable }
                let result = await notifications.sendTestNotification(language: settings.language)
                refreshNotificationPermissionStatus()
                return result
            }
        ) { [weak self] needsRefresh in
            guard let self else { return }
            engine.setEnabledIDs(settings.discoveryEngineProviderIDs)
            if settings.alertSettings.isAnyEnabled {
                notifications.requestAuthorizationIfNeeded()
            }
            scheduleRefreshTimer()
            evaluateAlerts(engine.readings)
            render(engine.readings)
            if needsRefresh {
                refreshAction()
            }
        }
    }

    @objc func downloadUpdateAction() {
        guard !isDownloadingUpdate else { return }
        guard case let .updateAvailable(_, latestVersion, releaseURL, downloadURL, assetSHA256, _) = latestUpdateResult else {
            return
        }
        guard let downloadURL, let assetSHA256 else {
            if UpdateChecker.isTrustedReleaseURL(releaseURL) {
                NSWorkspace.shared.open(releaseURL)
            } else {
                presentUpdateDownloadError(.untrustedURL, releaseURL: nil)
            }
            return
        }

        isDownloadingUpdate = true
        render(engine.readings)

        Task { [weak self] in
            guard let self else { return }
            let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            do {
                let artifact = try await UpdateChecker.downloadAndVerifyDMG(
                    from: downloadURL,
                    version: latestVersion,
                    expectedSHA256: assetSHA256,
                    destinationDirectory: downloadsDir
                )
                isDownloadingUpdate = false
                render(engine.readings)
                NSWorkspace.shared.open(artifact.fileURL)
            } catch let error as UpdateDownloadError {
                isDownloadingUpdate = false
                render(engine.readings)
                presentUpdateDownloadError(error, releaseURL: releaseURL)
            } catch {
                isDownloadingUpdate = false
                render(engine.readings)
                presentUpdateDownloadError(.ioFailure(error.localizedDescription), releaseURL: releaseURL)
            }
        }
    }

    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        quotaMenu.prepareForOpen()
        indicator.setMenuOpen(true)
        // The menu opens immediately with the cached rows; refresh only eligible providers.
        refreshAction(interactive: true)
    }

    func menuDidClose(_ menu: NSMenu) {
        indicator.setMenuOpen(false)
        quotaMenu.releaseAfterClose()
    }

    private func scheduleRefreshTimer() {
        timer?.invalidate()
        let next = Timer(timeInterval: engine.nextAdaptiveRefreshDelay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refreshAction() }
        }
        next.tolerance = 1
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func render(_ rows: [ConnectionReading], isRefreshing: Bool? = nil) {
        let expanded = expandedReadings(from: rows)
        let activeItems = QuotaPresentation.buildItems(
            from: expanded,
            order: settings.providerOrder,
            mode: settings.valueMode,
            onlyIDs: settings.menuBarProviderIDs
        )
        let lastUpdated = QuotaPresentation.latestSuccessfulFetch(in: rows)

        indicator.update(
            activeItems,
            mode: settings.menuBarDisplayMode,
            showPercentSign: settings.showPercentSign,
            lastUpdated: lastUpdated,
            language: settings.language
        )
        let updateItem = UpdateMenuItemState.from(
            result: latestUpdateResult,
            isDownloading: isDownloadingUpdate
        )
        quotaMenu.update(
            items: activeItems,
            lastUpdated: lastUpdated,
            language: settings.language,
            updateItem: updateItem,
            target: self
        )
        connections.update(
            rows: expanded,
            settings: settings,
            notificationsDenied: notificationsDenied
        )
    }

    private func expandedReadings(from rows: [ConnectionReading]) -> [ConnectionReading] {
        QuotaPresentation.expandedReadings(
            from: rows,
            enabledDisplayIDs: settings.enabledProviderIDs
        )
    }

    private func evaluateAlerts(_ rows: [ConnectionReading]) {
        let alerts = alertTracker.evaluate(rows, settings: settings.alertSettings)
        settings.saveAlertState(alertTracker.state)
        notifications.post(alerts, language: settings.language)
    }

    private func checkForUpdates(isAutomatic: Bool) async {
        if !isAutomatic { showUpdateResult = true }
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true

        let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let result = await updateChecker.checkLatest(currentVersion: currentVersion)
        if case .failed = result {
            // Keep prior lastUpdateCheckAt on transient failure so background check can retry later.
        } else {
            settings.lastUpdateCheckAt = Date()
        }
        if isAutomatic,
           case let .updateAvailable(_, latestVersion, _, _, _, _) = result,
           settings.lastNotifiedUpdateVersion != latestVersion {
            settings.lastNotifiedUpdateVersion = latestVersion
            notifications.postUpdateAvailable(version: latestVersion, language: settings.language)
        }
        latestUpdateResult = result
        isCheckingUpdates = false
        render(engine.readings)
        guard showUpdateResult else { return }
        showUpdateResult = false
        let lang = settings.language
        let alert = NSAlert()
        switch result {
        case let .updateAvailable(_, version, _, _, _, _):
            alert.messageText = L10n.t("Inferro \(version) is available", "Доступна Inferro \(version)", lang: lang)
            alert.informativeText = L10n.t("Download it from the Inferro menu.", "Скачать обновление можно в меню Inferro.", lang: lang)
        case .upToDate:
            alert.messageText = L10n.t("Inferro \(currentVersion) is up to date", "Установлена актуальная версия Inferro \(currentVersion)", lang: lang)
        case .failed:
            alert.alertStyle = .warning
            alert.messageText = L10n.t("Couldn’t check for updates", "Не удалось проверить обновления", lang: lang)
        }
        alert.addButton(withTitle: L10n.t("OK", "ОК", lang: lang))
        alert.runModal()
    }

    private func presentUpdateDownloadError(_ error: UpdateDownloadError, releaseURL: URL?) {
        let lang = settings.language
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.t("Update Download Failed", "Не удалось скачать обновление", lang: lang)
        alert.informativeText = error.localizedDescription(isRussian: lang == .ru)
        alert.addButton(withTitle: L10n.t("OK", "ОК", lang: lang))
        let canOpenRelease = releaseURL.map(UpdateChecker.isTrustedReleaseURL) ?? false
        if canOpenRelease {
            alert.addButton(withTitle: L10n.t("Open Release", "Открыть релиз", lang: lang))
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if canOpenRelease, response == .alertSecondButtonReturn, let releaseURL {
            NSWorkspace.shared.open(releaseURL)
        }
    }

    private func refreshNotificationPermissionStatus() {
        Task { [weak self] in
            guard let self else { return }
            let denied = await notifications.isAuthorizationDenied()
            notificationsDenied = denied
            connections.update(
                rows: expandedReadings(from: engine.readings),
                settings: settings,
                notificationsDenied: denied
            )
        }
    }
}
