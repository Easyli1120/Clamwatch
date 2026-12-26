import Foundation
import Combine
import WatchConnectivity

@MainActor
final class WatchSleepInbox: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var snapshot: PhoneSleepSnapshot?
    @Published private(set) var status: String?
    @Published private(set) var isRequesting = false
    private var pendingRequest: UUID?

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
            snapshot = PhoneSleepSnapshot(generatedAt: now, records: MainSleepSessions.sleepRecords(samples, observed: observed), message: nil)
            return
        }
        #endif
        guard WCSession.isSupported() else {
            status = "此设备无法与配对 iPhone 同步。"
            return
        }
        DrinkBridge.start()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ZHIXI_TEST_SLEEP"] != nil { return }
        #endif
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            if session.activationState == .notActivated { session.activate() }
            return
        }
        apply(session.receivedApplicationContext["sleepSnapshot"] as? Data)
        guard !isRequesting else { return }
        guard session.isCompanionAppInstalled else {
            status = "请在配对 iPhone 安装并打开「知息」，允许读取睡眠。"
            return
        }
        let request = UUID()
        let previousSnapshot = snapshot?.generatedAt
        pendingRequest = request
        isRequesting = true
        session.sendMessage(["requestSleep": true], replyHandler: { [weak self] reply in
            let payload = reply["sleepSnapshot"] as? Data
            let errorMessage = reply["sleepError"] as? String
            Task { @MainActor in
                guard let self, self.pendingRequest == request else { return }
                self.isRequesting = false
                self.pendingRequest = nil
                if let errorMessage {
                    if self.snapshot?.generatedAt == previousSnapshot { self.status = errorMessage }
                }
                else if payload == nil { self.status = "手机未返回睡眠记录，请重新同步。" }
                else { self.apply(payload) }
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pendingRequest == request else { return }
                self.isRequesting = false
                self.pendingRequest = nil
                if self.snapshot?.generatedAt == previousSnapshot {
                    self.status = "请将 iPhone 放在附近，打开手机上的「知息」同步睡眠。"
                }
            }
        })
    }

    private func apply(_ data: Data?) {
        guard let data else { return }
        guard let value = try? PropertyListDecoder().decode(PhoneSleepSnapshot.self, from: data) else {
            status = "无法读取同步结果，请确认手机和手表上的「知息」版本一致。"
            return
        }
        if let current = snapshot, current.generatedAt > value.generatedAt { return }
        snapshot = value
        status = nil
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let active = activationState == .activated && error == nil
        Task { @MainActor in
            if active {
                DrinkBridge.refresh()
                self.refresh()
            }
            else { self.status = "暂时无法连接 iPhone，请稍后重新同步。" }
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
