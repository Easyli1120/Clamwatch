import Foundation
import Combine
import WatchConnectivity
import HealthKit

@MainActor
final class WatchSleepInbox: NSObject, ObservableObject, WCSessionDelegate {
    private static let accessKey = "watch.sleep.didRequest"
    @Published private(set) var snapshot: PhoneSleepSnapshot?
    @Published private(set) var didRequest = UserDefaults.standard.bool(forKey: accessKey)
    @Published private(set) var authorizing = false
    @Published private var localRequest: UUID?
    @Published private var sync = SleepSyncState()
    @Published private var localIssue: String?
    @Published private var phoneIssue: String?
    private let reader = SleepHealthReader()
    private var local: PhoneSleepSnapshot?
    private var phone: PhoneSleepSnapshot?
    private var watchDays = Set<Date>()
    private var phoneDeadline: Task<Void, Never>?
    private var localDeadline: Task<Void, Never>?
    private var queueOnFailure = false

    var isRequesting: Bool {
        authorizing || localRequest != nil || (sync.pending != nil && !hasData)
    }

    private var hasData: Bool { snapshot?.records.isEmpty == false }
    var status: String? {
        if let localIssue { return localIssue }
        guard didRequest else { return nil }
        if hasData {
            if local?.records.isEmpty == false { return nil }
            if local?.records.isEmpty == true {
                return "手表暂无可读睡眠，正显示 iPhone 记录。"
            }
            return phoneIssue == nil ? nil : "正在显示上次的 iPhone 记录。"
        }
        if isRequesting { return "正在读取睡眠…" }
        if let phoneIssue {
            return local == nil ? phoneIssue : "手表暂无可读睡眠。" + phoneIssue
        }
        return local?.message ?? phone?.message ?? "暂未读到睡眠，请检查手表的健康权限。"
    }

    func sourceText(for night: MainSleepSession) -> String? {
        let fromWatch = watchDays.contains(night.day)
        guard let date = (fromWatch ? local : phone)?.generatedAt else { return nil }
        let time = date.formatted(.dateTime.month().day().hour().minute(.twoDigits))
        return (fromWatch ? "手表读取 · " : "iPhone 同步 · ") + time
    }

    private func rebuild() {
        guard local != nil || phone != nil else { return }
        let result = SleepRecordMerge.selections(watch: local?.records ?? [], phone: phone?.records ?? [], now: .now)
        watchDays = Set(result.filter(\.fromWatch).map(\.record.day))
        snapshot = PhoneSleepSnapshot(generatedAt: .now, records: result.map(\.record),
                                      message: result.isEmpty ? local?.message ?? phone?.message : nil)
    }

    override init() {
        super.init()
        #if DEBUG && targetEnvironment(simulator)
        if let fixture = ProcessInfo.processInfo.environment["ZHIXI_TEST_SLEEP"] {
            let now = Date.now
            let start = now.addingTimeInterval(-10 * 3600)
            let stages: [(SleepRecordStage, Int)] = fixture == "partial"
                ? [(.unspecified, 420)]
                : [(.core, 150), (.awake, 10), (.deep, 80), (.core, 120), (.rem, 120)]
            var cursor = start
            let rows = stages.map { stage, minutes in
                let end = cursor.addingTimeInterval(TimeInterval(minutes * 60))
                defer { cursor = end }
                return SleepRecord(interval: DateInterval(start: cursor, end: end), stage: stage,
                                   sourceID: "fixture", sourceName: "测试记录", isManual: false)
            }
            var samples = rows
            if fixture == "history" {
                for offset in 1...2 {
                    let past = start.addingTimeInterval(-Double(offset) * 86400)
                    var point = past
                    let spans: [(SleepRecordStage, Int)] = [(.core, 160), (.deep, 35), (.awake, 34),
                                                            (.rem, 45), (.core, 180 - 60 * offset)]
                    for (stage, minutes) in spans {
                        let end = point.addingTimeInterval(Double(minutes * 60))
                        samples.append(SleepRecord(interval: DateInterval(start: point, end: end), stage: stage,
                                                   sourceID: "fixture", sourceName: "测试记录", isManual: false))
                        point = end
                    }
                }
            }
            let observed = DateInterval(start: start.addingTimeInterval(-3 * 86400), end: now)
            didRequest = true
            let nights = MainSleepSessions.sleepRecords(samples, observed: observed)
            local = PhoneSleepSnapshot(generatedAt: now, records: Array(nights.prefix(1)), message: nil)
            if fixture == "history" {
                phone = PhoneSleepSnapshot(generatedAt: now, records: nights, message: nil)
            }
            rebuild()
            return
        }
        #endif
        refreshLocal()
        guard WCSession.isSupported() else { return }
        DrinkBridge.start()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // Consent is only requested by tapping the action on the sleep detail page.
    func requestAccess() async {
        guard !authorizing else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            localIssue = "此手表暂时无法读取健康数据。"
            return
        }
        authorizing = true
        defer { authorizing = false }
        do {
            try await reader.store.requestAuthorization(toShare: [], read: [reader.type])
            // HealthKit does not disclose a read denial. An empty query is valid.
            didRequest = true
            UserDefaults.standard.set(true, forKey: Self.accessKey)
            refresh(manual: true)
        } catch {
            localIssue = "睡眠授权未完成，请重试。"
        }
    }

    func refreshLocal(force: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ZHIXI_TEST_SLEEP"] != nil { return }
        #endif
        guard didRequest, localRequest == nil else { return }
        if !force, let last = local?.generatedAt, Date.now.timeIntervalSince(last) < 60 { return }
        let token = UUID()
        localRequest = token
        localIssue = nil
        let query = Task { [weak self, reader] in
            let value: Result<PhoneSleepSnapshot, Error>
            do { value = .success(try await reader.read()) }
            catch { value = .failure(error) }
            guard let self, self.localRequest == token else { return }
            self.localDeadline?.cancel()
            self.localDeadline = nil
            self.localRequest = nil
            switch value {
            case .success(let updated):
                self.local = updated
                self.rebuild()
            case .failure(let error):
                self.localIssue = (error as? HKError)?.code == .errorDatabaseInaccessible
                    ? "请解锁手表后刷新睡眠。"
                    : "手表暂时无法读取，请稍后刷新。"
            }
        }
        localDeadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled, let self, self.localRequest == token else { return }
            query.cancel()
            self.localRequest = nil
            self.localIssue = "手表读取超时，请重试。"
        }
    }

    func refresh(manual: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ZHIXI_TEST_SLEEP"] != nil { return }
        #endif
        refreshLocal(force: manual)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            if session.activationState == .notActivated { session.activate() }
            return
        }
        apply(session.receivedApplicationContext["sleepSnapshot"] as? Data)
        if sync.pending != nil {
            if manual { queueOnFailure = true }
            return
        }
        guard session.isCompanionAppInstalled else {
            phoneIssue = "可在配对的 iPhone 安装「知息」补全历史。"
            return
        }
        guard let request = sync.begin() else { return }
        queueOnFailure = manual
        phoneIssue = nil
        phoneDeadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.finish(request, message: "iPhone 回复超时。", retry: true)
        }
        session.sendMessage(["requestSleep": true], replyHandler: { [weak self] reply in
            let data = reply["sleepSnapshot"] as? Data
            let error = reply["sleepError"] as? String
            Task { @MainActor in
                guard let self, self.sync.pending == request else { return }
                if let error { self.finish(request, message: error) }
                else if let data { self.apply(data, replyTo: request) }
                else { self.finish(request, message: "iPhone 暂未返回睡眠记录。") }
            }
        }, errorHandler: { [weak self] error in
            let code = (error as? WCError)?.code
            Task { @MainActor in
                switch code {
                case .payloadTooLarge, .payloadUnsupportedTypes:
                    self?.finish(request, message: "无法传送睡眠摘要，请检查两端版本。")
                case .companionAppNotInstalled:
                    self?.finish(request, message: "配对的 iPhone 未安装「知息」。")
                case .messageReplyTimedOut:
                    self?.finish(request, message: "iPhone 回复超时。", retry: true)
                default:
                    self?.finish(request, message: "暂时无法连接 iPhone。", retry: true)
                }
            }
        })
    }

    private func finish(_ request: UUID, message: String?, retry: Bool = false) {
        guard sync.finish(request) else { return }
        phoneDeadline?.cancel()
        phoneDeadline = nil
        phoneIssue = message
        guard retry, queueOnFailure else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isCompanionAppInstalled else { return }
        // Send the intent only, never sleep records. Multiple offline taps need one request.
        if !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo["requestSleep"] as? Bool == true }) {
            session.transferUserInfo(["requestSleep": true])
        }
        phoneIssue = "等待 iPhone 补全历史。"
    }

    private func apply(_ data: Data?, replyTo request: UUID? = nil) {
        guard let data else { return }
        guard let value = try? PropertyListDecoder().decode(PhoneSleepSnapshot.self, from: data) else {
            let message = "无法读取睡眠摘要，请确认两端版本一致。"
            if let request { finish(request, message: message) }
            else if sync.pending == nil { phoneIssue = message }
            return
        }
        guard sync.accept(value.generatedAt, replyTo: request) else {
            if let request { finish(request, message: nil) }
            return
        }
        phoneDeadline?.cancel()
        phoneDeadline = nil
        phoneIssue = nil
        phone = value
        rebuild()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let active = activationState == .activated && error == nil
        Task { @MainActor in
            if active {
                DrinkBridge.refresh()
                self.refresh()
            }
            else { self.phoneIssue = "暂时无法连接 iPhone。" }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext["sleepSnapshot"] as? Data
        Task { @MainActor in
            DrinkBridge.receiveLatest()
            self.apply(data)
        }
    }
}
