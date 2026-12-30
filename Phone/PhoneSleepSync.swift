import Combine
import HealthKit
import UIKit
import WatchConnectivity

@MainActor
final class PhoneSleepSync: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneSleepSync()
    private static let requestKey = "phone.sleep.didRequest"
    private static let requestHint = "请在 iPhone 打开「知息」，允许读取睡眠。"
    private let reader = SleepHealthReader()
    private let session = WCSession.isSupported() ? WCSession.default : nil
    private var observer: HKObserverQuery?
    private var reading: Task<[String: Any], Never>?
    private var unlockObserver: AnyCancellable?
    private var retryAfterUnlock = false

    @Published private(set) var didRequest = UserDefaults.standard.bool(forKey: requestKey)
    @Published private(set) var requesting = false
    @Published private(set) var latest: PhoneSleepSnapshot?
    @Published private(set) var readMessage: String?
    @Published private(set) var watchMessage = "正在连接 Apple Watch"
    @Published private(set) var backgroundMessage: String?

    func start() {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewRecords.enabled {
            latest = PreviewRecords.nights()
            watchMessage = "模拟预览，不同步至手表"
            return
        }
        #endif
        DrinkBridge.start()
        unlockObserver = NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    // The unlock can race the reply from a query started while locked.
                    if let reading = self.reading { _ = await reading.value }
                    if self.retryAfterUnlock { _ = await self.refresh() }
                }
            }
        session?.delegate = self
        session?.activate()
        if session == nil { watchMessage = "这台设备不支持 Apple Watch 同步。" }
        if didRequest { observeSleep() }
    }

    func requestAccess() async {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewRecords.enabled { return }
        #endif
        guard !requesting else { return }
        guard HKHealthStore.isHealthDataAvailable() else { readMessage = "这台 iPhone 无法使用 Apple 健康。"; return }
        requesting = true
        defer { requesting = false }
        do {
            try await reader.store.requestAuthorization(toShare: [], read: [reader.type])
            didRequest = true
            UserDefaults.standard.set(true, forKey: Self.requestKey)
            observeSleep()
            _ = await refresh()
        } catch {
            readMessage = "睡眠读取授权未完成。\(error.localizedDescription)"
        }
    }

    private func observeSleep() {
        guard observer == nil, HKHealthStore.isHealthDataAvailable() else { return }
        let query = HKObserverQuery(sampleType: reader.type, predicate: nil) { [weak self] _, done, error in
            Task { @MainActor in
                defer { done() }
                guard let self else { return }
                if let error { self.backgroundMessage = "睡眠变更监听暂不可用。\(error.localizedDescription)"; return }
                // A change can arrive after an already-running query took its sample snapshot.
                if let previous = self.reading { _ = await previous.value }
                _ = await self.refresh()
            }
        }
        observer = query
        reader.store.execute(query)
        Task {
            do { try await reader.store.enableBackgroundDelivery(for: reader.type, frequency: .immediate) }
            catch { backgroundMessage = "后台更新暂不可用，打开此页仍可同步。\(error.localizedDescription)" }
        }
    }

    func refresh() async -> [String: Any] {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewRecords.enabled { return [:] }
        #endif
        guard didRequest else { return ["sleepError": Self.requestHint] }
        if let reading { return await reading.value }
        let task = Task { @MainActor () -> [String: Any] in
            defer { reading = nil }
            retryAfterUnlock = false
            do {
                let snapshot = try await reader.read()
                let data = try PropertyListEncoder().encode(snapshot)
                latest = snapshot
                readMessage = snapshot.message
                let reply = ["sleepSnapshot": data]
                publish(reply)
                return reply
            } catch {
                retryAfterUnlock = (error as? HKError)?.code == .errorDatabaseInaccessible
                let text = retryAfterUnlock
                    ? "iPhone 已锁定，暂时无法读取睡眠。请先解锁 iPhone。"
                    : "iPhone 暂未能读取睡眠。\(error.localizedDescription)"
                watchMessage = retryAfterUnlock ? "等待 iPhone 解锁后重试" : "本次未更新睡眠摘要"
                readMessage = text
                return ["sleepError": text]
            }
        }
        reading = task
        return await task.value
    }

    private func publish(_ payload: [String: Any]) {
        guard let session else { watchMessage = "这台设备不支持 Apple Watch 同步。"; return }
        guard session.activationState == .activated else { watchMessage = "正在连接 Apple Watch"; return }
        guard session.isPaired else { watchMessage = "请先配对 Apple Watch。"; return }
        guard session.isWatchAppInstalled else { watchMessage = "请在配对的 Apple Watch 安装「知息」。"; return }
        do {
            var context = session.applicationContext
            context.merge(payload) { _, new in new }
            try session.updateApplicationContext(context)
            watchMessage = "已提交，等待 Apple Watch 接收"
        } catch { watchMessage = "暂未提交到 Apple Watch。\(error.localizedDescription)" }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if let error { watchMessage = "连接 Apple Watch 失败。\(error.localizedDescription)" }
            else if state == .activated { updateWatchState() }
        }
    }

    private func updateWatchState() {
        guard let session else { return }
        DrinkBridge.refresh()
        if !session.isPaired { watchMessage = "请先配对 Apple Watch。" }
        else if !session.isWatchAppInstalled { watchMessage = "请在配对的 Apple Watch 安装「知息」。" }
        else {
            watchMessage = "已连接配对的 Apple Watch"
            if didRequest { Task { _ = await refresh() } }
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in updateWatchState() } }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in DrinkBridge.receiveLatest() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in JournalStore.shared.receive(nil) }
    }
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard userInfo["requestSleep"] as? Bool == true else { return }
        // A queued request has no reply handler. refresh() publishes the merged context.
        Task { @MainActor in _ = await refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler reply: @escaping ([String: Any]) -> Void) {
        guard message["requestSleep"] as? Bool == true else { reply(["sleepError": "未知请求"]); return }
        Task { @MainActor in reply(await refresh()) }
    }
}
