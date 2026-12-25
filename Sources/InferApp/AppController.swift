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
        enabledIDs: settings.discoveryEngineProviderIDs
    )
    private lazy var alertTracker = QuotaAlertTracker(state: settings.loadAlertState())
    private var refreshTask: Task<Void, Never>?
    private var timer: Timer?
    private var scheduledInterval: TimeInterval = 0
    private var dirty = false
    private var notificationsDenied = false
    private var latestUpdateResult: UpdateCheckResult?
    private var isCheckingUpdates = false
    private var quitArmedUntil: Date?
    private var quitDisarmWorkItem: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        quotaMenu.menu.delegate = self
        indicator.item.menu = quotaMenu.menu
        if settings.alertSettings.isAnyEnabled {
            notifications.requestAuthorizationIfNeeded()
        }
        refreshNotificationPermissionStatus()
        render(engine.readings)
        scheduleRefreshTimer()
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

    @objc func refreshAction() {
        guard refreshTask == nil else {
            dirty = true
            return
        }
        render(engine.readings, isRefreshing: true)
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let rows = await engine.refresh()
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
            if dirty {
                dirty = false
                refreshAction()
            }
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
            onTestNotification: { [weak self] in
                guard let self else { return .unavailable }
                let result = await notifications.sendTestNotification(language: settings.language)
                refreshNotificationPermissionStatus()
                return result
            },
            updateResult: latestUpdateResult,
            isCheckingUpdates: isCheckingUpdates,
            onCheckForUpdates: { [weak self] in
                await self?.checkForUpdates(isAutomatic: false)
            },
            onDownloadUpdate: { [weak self] in
                await self?.downloadAndVerifyLatestUpdate()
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

    @objc func quit() {
        let now = Date()
        if let armedUntil = quitArmedUntil, now <= armedUntil {
            quitDisarmWorkItem?.cancel()
            quitDisarmWorkItem = nil
            quitArmedUntil = nil
            NSApplication.shared.terminate(nil)
            return
        }
        quitDisarmWorkItem?.cancel()
        quitArmedUntil = now.addingTimeInterval(5.0)
        render(engine.readings)
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.quitArmedUntil = nil
                self.quitDisarmWorkItem = nil
                self.render(self.engine.readings)
            }
        }
        quitDisarmWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: work)
    }

    func menuWillOpen(_ menu: NSMenu) {
        quotaMenu.prepareForOpen()
        indicator.setMenuOpen(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        indicator.setMenuOpen(false)
        quotaMenu.releaseAfterClose()
    }

    private func scheduleRefreshTimer() {
        let interval = settings.refreshCadence.timeInterval
        guard timer == nil || scheduledInterval != interval else { return }
        timer?.invalidate()
        scheduledInterval = interval
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshAction() }
        }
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
        let isQuitArmed = quitArmedUntil.map { Date() <= $0 } ?? false
        quotaMenu.update(
            items: activeItems,
            lastUpdated: lastUpdated,
            language: settings.language,
            quitArmed: isQuitArmed,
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
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        connections.updateUpdateStatus(result: latestUpdateResult, isChecking: true)

        let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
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
        connections.updateUpdateStatus(result: result, isChecking: false)
    }

    private func downloadAndVerifyLatestUpdate() async -> Result<VerifiedUpdateArtifact, UpdateDownloadError>? {
        guard case let .updateAvailable(_, latestVersion, releaseURL, downloadURL, assetSHA256, _) = latestUpdateResult else {
            return nil
        }
        guard let downloadURL, let assetSHA256 else {
            if UpdateChecker.isTrustedReleaseURL(releaseURL) {
                NSWorkspace.shared.open(releaseURL)
            }
            return nil
        }
        let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        do {
            let artifact = try await UpdateChecker.downloadAndVerifyDMG(
                from: downloadURL,
                version: latestVersion,
                expectedSHA256: assetSHA256,
                destinationDirectory: downloadsDir
            )
            NSWorkspace.shared.open(artifact.fileURL)
            return .success(artifact)
        } catch let error as UpdateDownloadError {
            return .failure(error)
        } catch {
            return .failure(.ioFailure(error.localizedDescription))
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
