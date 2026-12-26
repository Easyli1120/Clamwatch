import Foundation

extension JournalEntry {
    var drink: JournalDrink? {
        switch item {
        case let .drink(value) where value.milliliters > 0: value
        case let .water(volume) where volume > 0:
            JournalDrink(kind: .water, name: DrinkKind.water.title, milliliters: volume, caffeineMilligrams: nil)
        default: nil
        }
    }
}

/// Each device owns its records. Replacing only the peer's snapshot propagates an undo
/// without reflecting received entries back to the originating device.
struct DrinkSnapshot: Codable, Equatable {
    struct Cup: Codable, Equatable {
        let id: UUID
        let date: Date
        let kind: DrinkKind
        let volume: Int

        var entry: JournalEntry {
            JournalEntry(id: id, date: date, item: .drink(JournalDrink(
                kind: kind, name: kind.title, milliliters: volume, caffeineMilligrams: nil)))
        }
    }

    let cups: [Cup]
    let goal: Int

    init(entries: [JournalEntry], goal: Int, now: Date = .now, calendar: Calendar = .current) {
        let start = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) ?? now
        self.goal = goal
        cups = entries.compactMap { row in
            guard row.date >= start, row.date <= now, let drink = row.drink else { return nil }
            return Cup(id: row.id, date: row.date, kind: drink.kind, volume: drink.milliliters)
        }
    }

    static func merge(local: [JournalEntry], peer: Self?) -> [JournalEntry] {
        guard let peer, !peer.cups.isEmpty else { return local }
        var ids = Set(local.map(\.id))
        let received = peer.cups.filter { (1...10000).contains($0.volume) && ids.insert($0.id).inserted }
        return (local + received.map(\.entry)).sorted { $0.date > $1.date }
    }
}

#if os(watchOS) || os(iOS)
import WatchConnectivity

@MainActor
enum DrinkBridge {
    private static let key = "zhixi.drinks.v1"
    private static var started = false

    static func start() {
        started = true
        JournalStore.shared.onSave = { publish() }
    }

    static func refresh() {
        receiveLatest()
        publish()
    }

    static func receiveLatest() {
        guard started, WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let journal = JournalStore.shared
        let context = WCSession.default.receivedApplicationContext
        guard let data = context[key] as? Data else {
            journal.receive(nil)
            return
        }
        guard let snapshot = try? PropertyListDecoder().decode(DrinkSnapshot.self, from: data) else {
            journal.syncIssue = "无法读取对端饮水记录，请确认两端版本一致。"
            return
        }
        guard snapshot != journal.companion else { return }
        let before = journal.latestDrink
        journal.receive(snapshot)
        journal.syncIssue = nil
        #if os(watchOS)
        if before != journal.latestDrink { HydrationReminders.shared.sync(journal) }
        #endif
    }

    static func publish() {
        guard started, WCSession.isSupported() else { return }
        let session = WCSession.default
        let journal = JournalStore.shared
        guard session.activationState == .activated, journal.loadError == nil else { return }
        #if os(iOS)
        guard session.isPaired && session.isWatchAppInstalled else {
            journal.syncIssue = "已保存在本机，等待配对的 Apple Watch 安装知息。"
            return
        }
        let goal = 0
        #else
        guard session.isCompanionAppInstalled else { return }
        let goal = UserDefaults.standard.integer(forKey: dailyGoalKey)
        #endif
        let snapshot = DrinkSnapshot(entries: journal.entries, goal: goal)
        var context = session.applicationContext
        if let data = context[key] as? Data,
           let sent = try? PropertyListDecoder().decode(DrinkSnapshot.self, from: data), sent == snapshot {
            journal.syncIssue = nil
            return
        }
        do {
            context[key] = try PropertyListEncoder().encode(snapshot)
            try session.updateApplicationContext(context)
            journal.syncIssue = nil
        } catch {
            journal.syncIssue = "饮水记录已保存在本机，暂时无法同步。"
        }
    }
}
#endif
