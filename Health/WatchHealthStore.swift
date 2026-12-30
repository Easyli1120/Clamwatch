import Combine
import Foundation
import HealthKit
import UserNotifications
import WidgetKit

struct WatchHealthData: Sendable {
    var hrv: [TimedValue] = []
    var rmssd: [TimedValue] = []
    var quietHeartRate: [TimedValue] = []
    var restingHeartRate: [TimedValue] = []

    func samples(for kind: SignalKind) -> [TimedValue] {
        switch kind {
        case .hrv: hrv
        case .quietHeartRate: quietHeartRate
        case .restingHeartRate: restingHeartRate
        }
    }

    mutating func replaceRecent(_ kind: SignalKind, since start: Date, with samples: [TimedValue]) {
        let updated = self.samples(for: kind).prefix { $0.date < start } + samples.filter { $0.date >= start }
        switch kind {
        case .hrv: hrv = Array(updated)
        case .quietHeartRate: quietHeartRate = Array(updated)
        case .restingHeartRate: restingHeartRate = Array(updated)
        }
    }
}

enum HRVReadStatus: Equatable {
    case needsAuthorization, loading, ready, empty, failed(String)
}

@MainActor
final class WatchHealthStore: ObservableObject {
    @Published private(set) var data = WatchHealthData()
    @Published private(set) var hrvHistoryReady = false
    @Published private(set) var hrvStatus: HRVReadStatus = .loading
    @Published private(set) var metricReadMessages: [SignalKind: String] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var message: String?
    @Published private(set) var didRequestAccess = UserDefaults.standard.bool(forKey: "healthAccessRequested")
    @Published private(set) var requestedPulse = UserDefaults.standard.bool(forKey: "pulseAccessRequested")
    @Published private(set) var requestingPulse = false
    var canQueryPulse: Bool { didRequestAccess || requestedPulse }

    @Published private(set) var didRequestRMSSDAccess = UserDefaults.standard.bool(forKey: "rmssdAccessRequested")
    @Published private(set) var rmssdMessage: String?
    @Published private(set) var alertsEnabled = UserDefaults.standard.bool(forKey: "deviationAlerts")
    @Published private(set) var pressureAlertsEnabled = UserDefaults.standard.object(forKey: "pressureAlertsEnabledAt") is Date
    @Published private(set) var pressureBackgroundUnavailable = false
    @Published private(set) var lowHRVAlertsEnabled = UserDefaults.standard.object(forKey: "lowHRVEnabledAt") is Date
    @Published private(set) var lowHRVBackgroundUnavailable = UserDefaults.standard.bool(forKey: "lowHRVBackgroundUnavailable")
    @Published private(set) var notificationPermissionDenied = false
    @Published private(set) var isUpdatingAlertSettings = false

    private let reader = HealthSignalReader()
    private let sleep: WatchSleepInbox
    @Published private(set) var needsPressureAccess = false

    init(sleep: WatchSleepInbox) {
        self.sleep = sleep
        // Preserve the old opt-in only for people who were already receiving joint alerts.
        if !defaults.bool(forKey: "separatePressureAlerts") {
            if alertsEnabled, selectedKind == .quietHeartRate,
               let since = defaults.object(forKey: "deviationAlertsEnabledAt") as? Date {
                defaults.set(since, forKey: "pressureAlertsEnabledAt")
                defaults.set(defaults.object(forKey: "deviationAlertLastDelivery"), forKey: "pressureLastDelivery")
                defaults.set(defaults.object(forKey: "alertIntervalMinutes"), forKey: "pressureIntervalMinutes")
                defaults.set(false, forKey: "deviationAlerts")
                pressureAlertsEnabled = true
                alertsEnabled = false
            }
            defaults.set(true, forKey: "separatePressureAlerts")
        }
        // A HealthKit wake-up can beat the first WatchConnectivity context on cold launch.
        sleepUpdates = sleep.$snapshot.compactMap { $0 }.sink { [weak self] snapshot in
            guard let self, self.pressureAlertsEnabled, !snapshot.records.isEmpty,
                  self.waitingForSleep || self.pressureWorker != nil else { return }
            Task { @MainActor in await self.refreshPressureAlert() }
        }
    }

    func assessment(now: Date) -> PressureAssessment {
        PressureAssessment(sedentary: metricReadMessages[.quietHeartRate] == nil ? data.quietHeartRate : [],
                           hrv: hrvHistoryReady ? data.hrv : [], nights: sleep.snapshot?.records ?? [], now: now)
    }

    // Bound to the whole active watch scene, not to the lifetime of its detail sheet.
    func followPressure() async {
        guard canQueryPulse else { return }
        await refreshPressureAccess()
        guard !Task.isCancelled else { return }
        await reader.followPressure(includePulse: false) { [weak self] in
            guard let self, self.isForeground, self.canQueryPulse else { return }
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["ZHIXI_TEST_PULSE"] == "scheduled",
               let last = self.data.quietHeartRate.last, last.value != 89 {
                self.data.quietHeartRate.append(TimedValue(date: .now, value: 89, source: "fixture"))
            }
            #endif
            let days = self.loadedKinds.contains(.quietHeartRate) ? 2 : 60
            async let heart: Void = self.refreshMetric(.quietHeartRate, days: days)
            await self.updateHRV()
            await heart
        }
    }

    private var lastGlanceRefresh: Date?

    private func refreshPressureAccess() async {
        guard canQueryPulse else { return }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ZHIXI_TEST_PULSE"] != nil { return }
        #endif
        let needs = await reader.needsPressureRequest()
        if !Task.isCancelled { needsPressureAccess = needs }
    }

    private let defaults = UserDefaults.standard
    private let notifications = UNUserNotificationCenter.current()
    private let alertKinds: Set<SignalKind> = [.hrv, .quietHeartRate]
    private var observers: [SignalKind: HKObserverQuery] = [:]
    private var isForeground = false
    private var loadedKinds: Set<SignalKind> = []
    private var hrvObserverAllowed = false
    private var hrvUpdateTask: Task<Void, Never>?
    private var hrvRevision = 0
    private var pendingKinds: Set<SignalKind> = []
    private var lastRead: [SignalKind: Date] = [:]
    private var lastPulseHistoryRead: Date?
    private var quietReadInProgress = false
    private var pendingQuietDays = 0
    private var pendingAlert = false
    private var pressureRevision = 0
    private var pressureWorker: Task<Void, Never>?
    private var sleepUpdates: AnyCancellable?
    private var waitingForSleep = false
    private var lowProcessing: Task<Void, Never>?
    private var lastSubmittedLowID: String?
    private var checkedLowDeliveryThisLaunch = false

    func requestAccess() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            message = "此设备无法读取健康数据。"
            return
        }
        do {
            try await reader.requestAccess()
            didRequestAccess = true
            defaults.set(true, forKey: "healthAccessRequested")
            message = nil
            restartObservers()
            startObserving()
            await refresh()
        } catch {
            message = "无法打开健康授权。\(error.localizedDescription)"
        }
    }

    func requestPulseAccess() async {
        guard !requestingPulse else { return }
        requestingPulse = true
        defer { requestingPulse = false }
        do {
            try await reader.store.requestAuthorization(toShare: [], read: HealthSignalReader.pressureReadTypes)
            requestedPulse = true
            defaults.set(true, forKey: "pulseAccessRequested")
            startObserving()
            await refreshReading(.quietHeartRate)
        } catch {
            metricReadMessages[.quietHeartRate] = "心率授权未完成，请在健康中检查。"
        }
    }

    func requestHRVAccess() async {
        guard hrvStatus != .loading else { return }
        do {
            guard HKHealthStore.isHealthDataAvailable() else {
                hrvStatus = .failed("此设备无法读取健康数据。")
                return
            }
            hrvStatus = .loading
            try await authorizeHRV()
            await updateHRV()
        } catch {
            hrvStatus = .failed("无法打开 HRV 读取授权。\(error.localizedDescription)")
        }
    }

    private func authorizeHRV() async throws {
        try await reader.store.requestAuthorization(toShare: [], read: [HealthSignalReader.quantityType(.hrv)])
        // An observer that failed before the user made a decision may have stopped sending updates.
        if let prior = observers.removeValue(forKey: .hrv) { reader.store.stop(prior) }
        hrvObserverAllowed = true
        startObserving()
    }

    func requestRMSSDAccess() async {
        guard #available(watchOS 27.0, macOS 27.0, *), HKHealthStore.isHealthDataAvailable() else { return }
        do {
            try await reader.store.requestAuthorization(toShare: [], read: [HKQuantityType(.heartRateVariabilityRMSSD)])
            didRequestRMSSDAccess = true
            defaults.set(true, forKey: "rmssdAccessRequested")
            await refreshRMSSD()
        } catch {
            rmssdMessage = "无法打开 RMSSD 授权。\(error.localizedDescription)"
        }
    }

    private func refreshRMSSD() async {
        guard didRequestRMSSDAccess else { return }
        do {
            data.rmssd = try await reader.rmssd()
            rmssdMessage = nil
        } catch {
            rmssdMessage = "暂时无法读取 RMSSD。\(error.localizedDescription)"
        }
    }

    func refreshReading(_ kind: SignalKind) async {
        if kind == .hrv { await updateHRV() }
        else if kind == .quietHeartRate {
            async let heart: Void = refreshMetric(kind, days: 60)
            async let access: Void = refreshPressureAccess()
            await updateHRV()
            _ = await (heart, access)
        } else { await refreshMetric(kind, days: 60) }
    }

    func refresh(enteringForeground: Bool = false) async {
        // Every activation rechecks pulse independently of HRV, settings and notifications.
        // On a warm return keep today's loaded baseline and replace just the recent samples.
        let warm = enteringForeground && lastPulseHistoryRead.map(Calendar.current.isDateInToday) == true
        async let quiet: Void = refreshMetric(.quietHeartRate, days: warm ? 2 : 60)
        async let hrv: Void = updateHRV()
        if !isRefreshing {
            isRefreshing = true
            async let resting: Void = refreshMetric(.restingHeartRate, days: 60)
            async let rmssd: Void = refreshRMSSD()
            _ = await (hrv, quiet, resting, rmssd)
            isRefreshing = false
            let pending = pendingKinds
            pendingKinds.removeAll()
            for kind in pending { await handleChange(kind) }
        } else {
            _ = await (hrv, quiet)
        }
    }

    // One worker coalesces changes. A superseded result may never overwrite a newer observation.
    private func updateHRV() async {
        hrvRevision += 1
        if let running = hrvUpdateTask { await running.value; return }
        let task = Task {
            repeat {
                let revision = hrvRevision
                await readHRV(revision: revision)
                if revision == hrvRevision { break }
            } while true
            hrvUpdateTask = nil
        }
        hrvUpdateTask = task
        await task.value
    }

    private func readHRV(revision: Int) async {
        hrvHistoryReady = false
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ZHIXI_TEST_HRV"] == "empty" {
            clearHRV(status: .empty)
            return
        }
        if ProcessInfo.processInfo.environment["ZHIXI_TEST_HRV"] == "week" {
            if data.hrv.isEmpty {
                let time = Date.now.addingTimeInterval(-12 * 60)
                data.hrv = [49, 48, 33, 55, 45, 37, 52, 42, 54.2].enumerated().map { index, value in
                    TimedValue(date: Calendar.current.date(byAdding: .day, value: index - 8, to: time)!, value: value, source: "fixture", duration: 60)
                }
            }
            hrvStatus = .ready
            hrvHistoryReady = true
            return
        }
        #endif
        var publishedLatest = false
        do {
            guard HKHealthStore.isHealthDataAvailable() else {
                clearHRV(status: .failed("此设备无法读取健康数据。"))
                return
            }
            if !hrvObserverAllowed {
                let status = try await reader.store.statusForAuthorizationRequest(toShare: [], read: [HealthSignalReader.quantityType(.hrv)])
                guard revision == hrvRevision else { return }
                if status == .shouldRequest {
                    clearHRV(status: .needsAuthorization)
                    return
                }
            }
            let now = Date.now
            let latest = try await reader.latestHRV(now: now)
            guard revision == hrvRevision else { return }
            // Even a successful empty query must clear readings that may have been deleted or made private.
            hrvObserverAllowed = true
            startObserving()
            guard let latest else {
                clearHRV(status: .empty)
                return
            }
            if data.hrv.last != latest { data.hrv = data.hrv.prefix { $0.date < latest.date } + [latest] }
            hrvStatus = .ready
            publishedLatest = true

            let history = try await reader.quantities(.hrv, days: 60, now: now)
            guard revision == hrvRevision else { return }
            // Older measurements can still be the latest even if the recent history window is empty.
            let readings = latest.date < reader.startDate(days: 60, now: now) && history.isEmpty ? [latest] : history
            if data.hrv != readings { data.hrv = readings }
            hrvStatus = data.hrv.isEmpty ? .empty : .ready
            hrvHistoryReady = !data.hrv.isEmpty
            WidgetCenter.shared.reloadTimelines(ofKind: "CalmHRV")
            await evaluateAlerts(samples: data.hrv, kind: .hrv)
        } catch {
            guard revision == hrvRevision else { return }
            let code = (error as? HKError)?.code
            if code == .errorAuthorizationNotDetermined { clearHRV(status: .needsAuthorization) }
            else if code == .errorAuthorizationDenied { clearHRV(status: .empty) }
            else if !publishedLatest {
                hrvStatus = .failed(code == .errorDatabaseInaccessible
                    ? "健康数据暂时锁定，解锁手表后会重新读取。"
                    : "暂时无法读取 HRV，可在设置中刷新。")
            }
        }
    }

    private func clearHRV(status: HRVReadStatus) {
        if status == .needsAuthorization {
            hrvObserverAllowed = false
            if let observer = observers.removeValue(forKey: .hrv) { reader.store.stop(observer) }
        }
        let hadReading = !data.hrv.isEmpty
        if hadReading { data.hrv = [] }
        hrvStatus = status
        if hadReading { WidgetCenter.shared.reloadTimelines(ofKind: "CalmHRV") }
    }

    private func refreshMetric(_ kind: SignalKind, days: Int) async {
        guard didRequestAccess || (kind == .quietHeartRate && requestedPulse) else { return }
        #if DEBUG && targetEnvironment(simulator)
        if kind == .quietHeartRate, let fixture = ProcessInfo.processInfo.environment["ZHIXI_TEST_PULSE"] {
            if data.quietHeartRate.isEmpty {
                let samples = PulseEstimate.sampleReadings
                switch fixture {
                case "previous":
                    data.quietHeartRate = samples.map { value in
                        TimedValue(date: value.date.addingTimeInterval(-1800), value: value.value, source: value.source)
                    }
                case "learning": data.quietHeartRate = Array(samples.suffix(4))
                default: data.quietHeartRate = samples
                }
            }
            return
        }
        #endif
        if kind == .quietHeartRate {
            // A change during the query needs a second read, but an incremental
            // result must never win a race with the initial history load.
            if quietReadInProgress {
                pendingQuietDays = max(pendingQuietDays, days)
                return
            }
            quietReadInProgress = true
            var span = days
            repeat {
                pendingQuietDays = 0
                await readMetric(kind, days: span)
                span = pendingQuietDays
            } while span > 0
            quietReadInProgress = false
            if metricReadMessages[kind] == nil {
                await evaluateAlerts(samples: data.quietHeartRate, kind: kind)
            }
        } else {
            await readMetric(kind, days: days)
        }
    }

    private func readMetric(_ kind: SignalKind, days: Int) async {
        let now = Date.now
        do {
            let samples = try await reader.quantities(kind, days: days, now: now)
            guard now >= lastRead[kind, default: .distantPast] else { return }
            lastRead[kind] = now
            if days == 60 {
                if kind == .quietHeartRate {
                    data.quietHeartRate = samples
                    lastPulseHistoryRead = now
                } else { data.restingHeartRate = samples }
            } else {
                data.replaceRecent(kind, since: reader.startDate(days: days, now: now), with: samples)
            }
            loadedKinds.insert(kind)
            metricReadMessages[kind] = nil
            if kind == .quietHeartRate {
                if now.timeIntervalSince(lastGlanceRefresh ?? .distantPast) >= PressureCadence.interval {
                    lastGlanceRefresh = now
                    WidgetCenter.shared.reloadTimelines(ofKind: "CalmPressure")
                }
            }
        } catch {
            guard now >= lastRead[kind, default: .distantPast] else { return }
            if let hkError = error as? HKError, [.errorAuthorizationDenied, .errorAuthorizationNotDetermined].contains(hkError.code) {
                if kind == .quietHeartRate {
                    data.quietHeartRate = []
                    lastPulseHistoryRead = nil
                } else { data.restingHeartRate = [] }
                loadedKinds.remove(kind)
            }
            metricReadMessages[kind] = "暂时无法读取\(kind.label)，可在设置中管理读取授权。"
        }
    }

    private var selectedKind: SignalKind {
        SignalKind(rawValue: defaults.string(forKey: "signalKind") ?? "") ?? .hrv
    }

    func setForeground(_ active: Bool) {
        let entering = active && !isForeground
        isForeground = active
        startObserving()
        if entering {
            Task { await refresh(enteringForeground: true) }
            Task {
                _ = await notificationPermission()
                if pressureAlertsEnabled && (!checkedPressureDelivery || pressureBackgroundUnavailable) {
                    await registerPressureDelivery()
                }
                await retryLowBackgroundIfNeeded()
            }
        }
    }

    private var pressureDelivery = false
    private var checkedPressureDelivery = false
    private var backgroundKinds: Set<SignalKind> {
        var kinds: Set<SignalKind> = pressureAlertsEnabled ? alertKinds : []
        if alertsEnabled || lowHRVAlertsEnabled { kinds.insert(.hrv) }
        if canQueryPulse { kinds.insert(.quietHeartRate) }
        return kinds
    }

    // Reconcile queries during launch too: a background delivery can precede the first scene.
    func startObserving() {
        var wanted = backgroundKinds
        if canQueryPulse && !pressureDelivery && !pressureAlertsEnabled {
            pressureDelivery = true
            Task {
                do { try await enableBackground(.quietHeartRate) }
                catch { pressureDelivery = false }
            }
        }
        if isForeground {
            if didRequestAccess { wanted.insert(.restingHeartRate) }
            if canQueryPulse { wanted.insert(.quietHeartRate) }
            if hrvObserverAllowed { wanted.insert(.hrv) }
        }
        for kind in Set(observers.keys).subtracting(wanted) {
            if let query = observers.removeValue(forKey: kind) { reader.store.stop(query) }
        }
        for kind in wanted.subtracting(observers.keys) {
            let query = HKObserverQuery(sampleType: HealthSignalReader.quantityType(kind),
                                        predicate: HealthSignalReader.motionFilter(for: kind)) { [weak self] _, completion, error in
                // HealthKit's completion has no Sendable annotation. Only this task ever invokes it.
                nonisolated(unsafe) let finishDelivery = completion
                Task { @MainActor in
                    defer { finishDelivery() }
                    guard error == nil else { return }
                    await self?.handleChange(kind)
                }
            }
            observers[kind] = query
            reader.store.execute(query)
        }
    }

    private func restartObservers() {
        for observer in observers.values { reader.store.stop(observer) }
        observers.removeAll()
    }

    private func handleChange(_ kind: SignalKind) async {
        if !isForeground && kind == .quietHeartRate && canQueryPulse {
            WidgetCenter.shared.reloadTimelines(ofKind: "CalmPressure")
        }
        if isForeground {
            if kind == .hrv {
                await updateHRV()
                return
            }
            if isRefreshing && kind != .quietHeartRate { pendingKinds.insert(kind); return }
            await refreshMetric(kind, days: loadedKinds.contains(kind) ? 2 : 60)
        } else if kind == .hrv && (lowHRVAlertsEnabled || (alertsEnabled && selectedKind == .hrv)) {
            do {
                let samples = try await reader.quantities(kind, days: 32, now: .now)
                await evaluateAlerts(samples: samples, kind: kind)
                if kind == .hrv { WidgetCenter.shared.reloadTimelines(ofKind: "CalmHRV") }
            } catch {
                // Keep the cursor unchanged; foreground refresh or the next HealthKit delivery retries.
                if pressureAlertsEnabled { await refreshPressureAlert() }
            }
        } else if pressureAlertsEnabled && alertKinds.contains(kind) {
            if kind == .hrv { WidgetCenter.shared.reloadTimelines(ofKind: "CalmHRV") }
            await refreshPressureAlert()
        }
    }

    private func registerPressureDelivery() async {
        checkedPressureDelivery = true
        var failed = false
        for kind in alertKinds {
            do { try await enableBackground(kind) }
            catch { failed = true }
        }
        pressureBackgroundUnavailable = failed
    }

    func setPressureAlertsEnabled(_ enabled: Bool) async {
        guard !isUpdatingAlertSettings, enabled != pressureAlertsEnabled else { return }
        isUpdatingAlertSettings = true
        defer { isUpdatingAlertSettings = false }
        if !enabled {
            let previous = backgroundKinds
            defaults.removeObject(forKey: "pressureAlertsEnabledAt")
            pressureAlertsEnabled = false
            pressureRevision += 1
            waitingForSleep = false
            pressureBackgroundUnavailable = false
            startObserving()
            await disableBackground(previous.subtracting(backgroundKinds))
            return
        }
        do {
            guard HKHealthStore.isHealthDataAvailable() else {
                message = "此设备无法读取健康数据。"
                return
            }
            try await reader.store.requestAuthorization(toShare: [], read: HealthSignalReader.pressureReadTypes)
            defaults.set(true, forKey: "pulseAccessRequested")
            requestedPulse = true
            hrvObserverAllowed = true
            _ = try await notifications.requestAuthorization(options: [.alert, .sound])
            guard await notificationPermission() else {
                message = "请在系统通知设置中允许「知息」发送提醒。"
                return
            }
            await registerPressureDelivery()
            defaults.set(Date.now, forKey: "pressureAlertsEnabledAt")
            pressureAlertsEnabled = true
            message = nil
            restartObservers()
            startObserving()
            if isForeground { Task { await refreshReading(.quietHeartRate) } }
        } catch {
            message = "无法启用压力提醒。\(error.localizedDescription)"
        }
    }

    func setAlertsEnabled(_ value: Bool) async {
        await setAlerts(value, lowHRV: false)
    }

    func setLowHRVAlertsEnabled(_ value: Bool) async {
        await setAlerts(value, lowHRV: true)
    }

    private func setAlerts(_ enabled: Bool, lowHRV: Bool) async {
        guard !isUpdatingAlertSettings, (lowHRV ? lowHRVAlertsEnabled : alertsEnabled) != enabled else { return }
        isUpdatingAlertSettings = true
        defer { isUpdatingAlertSettings = false }
        let previous = backgroundKinds
        if !enabled {
            if lowHRV {
                defaults.removeObject(forKey: "lowHRVEnabledAt")
                lowHRVAlertsEnabled = false
                setLowBackgroundUnavailable(false)
                lastSubmittedLowID = nil
                try? LowHRVCheckpoint.remove()
            } else {
                alertsEnabled = false
                defaults.set(false, forKey: "deviationAlerts")
            }
            startObserving()
            await disableBackground(previous.subtracting(backgroundKinds))
            return
        }

        let requested: Set<SignalKind> = [.hrv]
        do {
            if lowHRV {
                guard HKHealthStore.isHealthDataAvailable() else {
                    message = "此设备无法读取健康数据。"
                    return
                }
                try await authorizeHRV()
                if isForeground { Task { await updateHRV() } }
            } else if !didRequestAccess {
                message = "请先打开健康数据授权，再启用提醒。"
                return
            }
            _ = try await notifications.requestAuthorization(options: [.alert, .sound])
            guard await notificationPermission() else {
                message = "通知权限已关闭，可以在系统通知设置中开启。"
                return
            }
            let needsRetry = lowHRVBackgroundUnavailable && requested.contains(.hrv)
            let needed = requested.subtracting(previous).union(needsRetry ? [.hrv] : [])
            for kind in needed {
                do {
                    try await enableBackground(kind)
                } catch {
                    if !lowHRV { throw error }
                    setLowBackgroundUnavailable(true)
                }
            }
            let now = Date.now
            if lowHRV {
                try LowHRVCheckpoint.save(LowHRVMonitor(enabledAt: now))
                defaults.set(now, forKey: "lowHRVEnabledAt")
                lowHRVAlertsEnabled = true
            } else {
                defaults.set(now, forKey: "deviationAlertsEnabledAt")
                defaults.set(true, forKey: "deviationAlerts")
                alertsEnabled = true
            }
            message = nil
            startObserving()
            if lowHRV, isForeground { await updateHRV() }
        } catch {
            await disableBackground(requested.subtracting(previous))
            message = "启用提醒失败。\(error.localizedDescription)"
        }
    }

    private func notificationPermission() async -> Bool {
        let status = await notifications.notificationSettings().authorizationStatus
        notificationPermissionDenied = status == .denied
        return status == .authorized || status == .provisional
    }

    private func enableBackground(_ kind: SignalKind) async throws {
        try await reader.store.enableBackgroundDelivery(for: HealthSignalReader.quantityType(kind), frequency: .hourly)
        if kind == .quietHeartRate { pressureDelivery = true }
        if kind == .hrv {
            checkedLowDeliveryThisLaunch = true
            setLowBackgroundUnavailable(false)
        }
    }

    private func disableBackground(_ kinds: Set<SignalKind>) async {
        for kind in kinds {
            try? await reader.store.disableBackgroundDelivery(for: HealthSignalReader.quantityType(kind))
        }
    }

    private func setLowBackgroundUnavailable(_ unavailable: Bool) {
        lowHRVBackgroundUnavailable = unavailable
        defaults.set(unavailable, forKey: "lowHRVBackgroundUnavailable")
    }

    private func retryLowBackgroundIfNeeded() async {
        guard lowHRVAlertsEnabled, !isUpdatingAlertSettings,
              lowHRVBackgroundUnavailable || !checkedLowDeliveryThisLaunch else { return }
        isUpdatingAlertSettings = true
        defer { isUpdatingAlertSettings = false }
        do { try await enableBackground(.hrv) }
        catch { setLowBackgroundUnavailable(true) }
    }

    private func evaluateAlerts(samples: [TimedValue], kind: SignalKind) async {
        // Prefer a single, more informative joint alert when both rules match this SDNN.
        if pressureAlertsEnabled, alertKinds.contains(kind) { await refreshPressureAlert() }
        if kind == .hrv, lowHRVAlertsEnabled {
            // Serialize the cursor update, filesystem checkpoint and notification receipt across observer callbacks.
            while let pending = lowProcessing { await pending.value }
            guard let enabledAt = defaults.object(forKey: "lowHRVEnabledAt") as? Date else { return }
            let task = Task {
                defer { lowProcessing = nil }
                await checkLowHRV(samples: samples, enabledAt: enabledAt)
            }
            lowProcessing = task
            await task.value
        } else if alertsEnabled, selectedKind == .hrv, kind == .hrv {
            await checkForHRVTrend(samples: samples)
        }
    }

    private func refreshPressureAlert() async {
        guard pressureAlertsEnabled else { return }
        pressureRevision += 1
        if let running = pressureWorker { await running.value; return }
        let task = Task {
            repeat {
                let revision = pressureRevision
                await checkPressure(revision: revision)
                if revision == pressureRevision { break }
            } while true
            pressureWorker = nil
        }
        pressureWorker = task
        await task.value
    }

    private func checkLowHRV(samples: [TimedValue], enabledAt: Date) async {
        func sameSession() -> Bool { defaults.object(forKey: "lowHRVEnabledAt") as? Date == enabledAt }
        guard sameSession() else { return }
        do {
            var monitor = try LowHRVCheckpoint.read(enabledAt: enabledAt)
            let previous = monitor
            let now = Date.now
            let cutoff = reader.startDate(days: 32, now: now)
            let notice = monitor.consume(samples.filter { $0.date >= cutoff }, now: now)
            // Save pending decisions first. A failed notification can be retried from this checkpoint.
            if previous != monitor { try LowHRVCheckpoint.save(monitor) }
            guard let notice, await notificationPermission(), sameSession() else { return }
            if lastPressureHRV == notice.sample.date {
                monitor.markDelivered(episodeID: notice.episodeID)
                try LowHRVCheckpoint.save(monitor)
                return
            }
            let id = "low-hrv-\(notice.episodeID.timeIntervalSinceReferenceDate.bitPattern)"
            let submitted = lastSubmittedLowID == id
            if !submitted {
                // Recover if the process stopped between submitting the request and saving its receipt.
                let delivered = await notifications.deliveredNotifications()
                guard sameSession() else { return }
                if !delivered.contains(where: { $0.request.identifier == id }) {
                    let content = UNMutableNotificationContent()
                    content.title = "HRV 低于个人基线"
                    let time = notice.sample.date.formatted(date: .omitted, time: .shortened)
                    let value = notice.sample.value.formatted(.number.precision(.fractionLength(1)))
                    let baseline = notice.baseline.formatted(.number.precision(.fractionLength(1)))
                    content.body = "\(time) 的 SDNN 为 \(value) ms，个人基线为 \(baseline) ms。"
                    content.sound = .default
                    try await notifications.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                }
                guard sameSession() else {
                    notifications.removePendingNotificationRequests(withIdentifiers: [id])
                    notifications.removeDeliveredNotifications(withIdentifiers: [id])
                    return
                }
                lastSubmittedLowID = id
            }
            monitor.markDelivered(episodeID: notice.episodeID)
            try LowHRVCheckpoint.save(monitor)
        } catch {
            if sameSession() { message = "低 HRV 提醒暂未完成，下次更新将重试。\(error.localizedDescription)" }
        }
    }

    private var lastPressureHRV: Date? { defaults.object(forKey: "pressureLastHRV") as? Date }

    private func checkPressure(revision: Int) async {
        let now = Date.now
        waitingForSleep = false
        guard pressureAlertsEnabled, let enabledAt = defaults.object(forKey: "pressureAlertsEnabledAt") as? Date,
              let latest = try? await reader.latestHRV(now: now),
              now.timeIntervalSince(latest.date) < 20 * 60, revision == pressureRevision,
              latest.date > (lastPressureHRV ?? .distantPast) else { return }
        // Give the watch time to restore its paired context before acknowledging a cold wake.
        // The subscription in init also handles a later arrival without keeping the app awake.
        if sleep.snapshot == nil {
            for _ in 0..<10 where sleep.snapshot == nil && pressureRevision == revision {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        guard revision == pressureRevision else { return }
        guard let snapshot = sleep.snapshot, !snapshot.records.isEmpty else {
            waitingForSleep = true
            return
        }
        async let heart = reader.quantities(.quietHeartRate, days: 32, now: now)
        async let variability = reader.quantities(.hrv, days: 32, now: now)
        guard let (pulse, hrv) = try? await (heart, variability) else { return }
        let assessment = PressureAssessment(sedentary: pulse, hrv: hrv, nights: snapshot.records, now: .now)
        waitingForSleep = assessment.state == .missingSleep
        func currentSession() -> Bool {
            pressureAlertsEnabled && defaults.object(forKey: "pressureAlertsEnabledAt") as? Date == enabledAt
        }
        guard let notice = PressureNotice(assessment: assessment, enabledAt: enabledAt, now: .now),
              revision == pressureRevision, await notificationPermission(), currentSession() else { return }
        let delivered = await notifications.deliveredNotifications()
        guard revision == pressureRevision, currentSession(), snapshot.generatedAt == sleep.snapshot?.generatedAt,
              notice.allowsDelivery(lastHRV: lastPressureHRV,
                                    lastDelivery: defaults.object(forKey: "pressureLastDelivery") as? Date,
                                    intervalMinutes: defaults.integer(forKey: "pressureIntervalMinutes"), now: .now)
        else { return }
        let id = notice.identifier
        do {
            if !delivered.contains(where: { $0.request.identifier == id }) {
                let content = UNMutableNotificationContent()
                content.title = notice.title
                content.body = notice.body
                content.sound = .default
                content.userInfo = ["route": "pressure"]
                try await notifications.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            }
            guard currentSession() else {
                notifications.removePendingNotificationRequests(withIdentifiers: [id])
                notifications.removeDeliveredNotifications(withIdentifiers: [id])
                return
            }
            defaults.set(notice.hrvDate, forKey: "pressureLastHRV")
            defaults.set(Date.now, forKey: "pressureLastDelivery")
        } catch {
            message = "暂时无法发送压力提醒，下次数据更新时重试。"
        }
    }

    private func checkForHRVTrend(samples: [TimedValue]) async {
        let now = Date.now
        guard alertsEnabled, selectedKind == .hrv, !lowHRVAlertsEnabled, !pendingAlert,
              let enabledAt = defaults.object(forKey: "deviationAlertsEnabledAt") as? Date,
              let reading = SignalAnalysis(samples: samples, kind: .hrv, now: now).latest,
              reading.isElevatedLoad, now.timeIntervalSince(reading.sample.date) <= 2 * 3600 else { return }
        pendingAlert = true
        defer { pendingAlert = false }
        let sampleDate = reading.sample.date
        guard sampleDate > enabledAt else { return }
        let body = "\(sampleDate.formatted(date: .omitted, time: .shortened)) 的心率变异性低于你的平时范围。"
        let lastSample = defaults.object(forKey: "deviationAlertLastSample") as? Date
        if let lastSample, sampleDate <= lastSample { return }
        let lastDelivery = defaults.object(forKey: "deviationAlertLastDelivery") as? Date ?? lastSample
        let setting = defaults.integer(forKey: "alertIntervalMinutes")
        let minutes = [15, 30, 60, 120, 240].contains(setting) ? setting : 120
        if let lastDelivery, now.timeIntervalSince(lastDelivery) < Double(minutes * 60) { return }
        guard await notificationPermission(), alertsEnabled, selectedKind == .hrv,
              !lowHRVAlertsEnabled, lastPressureHRV != sampleDate,
              defaults.object(forKey: "deviationAlertsEnabledAt") as? Date == enabledAt else { return }
        let content = UNMutableNotificationContent()
        content.title = "个人趋势提醒"
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: "deviation-\(sampleDate.timeIntervalSince1970)",
                                            content: content, trigger: nil)
        do {
            try await notifications.add(request)
            defaults.set(sampleDate, forKey: "deviationAlertLastSample")
            defaults.set(Date.now, forKey: "deviationAlertLastDelivery")
        } catch {
            message = "暂时无法发送趋势提醒。\(error.localizedDescription)"
        }
    }
}

private enum LowHRVCheckpoint {
    private static func url() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return base.appendingPathComponent("low-hrv-state.plist")
    }

    static func read(enabledAt: Date) throws -> LowHRVMonitor {
        let file = try url()
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Preferences can be restored to another watch without the device-local checkpoint.
            let restored = LowHRVMonitor(enabledAt: enabledAt)
            try save(restored)
            return restored
        }
        let state = try PropertyListDecoder().decode(LowHRVMonitor.self, from: data)
        guard state.enabledAt == enabledAt else { throw CocoaError(.fileReadCorruptFile) }
        return state
    }

    static func save(_ state: LowHRVMonitor) throws {
        var file = try url()
        let bytes = try PropertyListEncoder().encode(state)
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }

    static func remove() throws {
        try FileManager.default.removeItem(at: url())
    }
}
