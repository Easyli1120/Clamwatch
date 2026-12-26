#if os(watchOS)
import SwiftUI
import UserNotifications

@MainActor
final class HydrationReminders: ObservableObject {
    static let shared = HydrationReminders()
    private static let preference = "journal.hydrationReminders.v1"
    private let center = UNUserNotificationCenter.current()
    @Published private(set) var schedule = HydrationReminderSchedule.restored(
        from: UserDefaults.standard.data(forKey: HydrationReminders.preference)
    )
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var next: Date?
    private var lastDrink: Date?
    private var journalReady = false
    private var pending = false
    private var mayRequest = false

    private init() {}

    func sync(_ journal: JournalStore, ask: Bool = false) {
        journalReady = journal.loadError == nil
        if journalReady { lastDrink = journal.latestDrink }
        update(ask: ask)
    }

    // Serialise notification changes. An undo during an authorisation prompt must win.
    func update(_ proposed: HydrationReminderSchedule? = nil, ask: Bool = false) {
        if let proposed {
            guard proposed.isValid else { return }
            guard let data = try? JSONEncoder().encode(proposed) else { return }
            UserDefaults.standard.set(data, forKey: Self.preference)
            schedule = proposed
        }
        mayRequest = mayRequest || ask
        pending = true
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            while pending {
                pending = false
                let ask = mayRequest
                mayRequest = false
                do {
                    try await apply(schedule, after: lastDrink, ask: ask)
                } catch {
                    message = "喝水提醒暂未更新，请重试。"
                }
            }
        }
    }

    private func apply(_ plan: HydrationReminderSchedule, after drink: Date?, ask: Bool) async throws {
        let id = HydrationReminderSchedule.nextID
        if plan.enabled && plan.timing == .afterDrink && !journalReady {
            message = "请解锁手表后重新读取饮水记录。"
            return
        }
        let requests = await center.pendingNotificationRequests()
        let changes = plan.changes(pending: requests.map(\.identifier))
        let target = plan.nextReminder(after: drink)
        var remove = changes.remove
        if target == nil, requests.contains(where: { $0.identifier == id }) { remove.append(id) }
        if !remove.isEmpty { center.removePendingNotificationRequests(withIdentifiers: remove) }
        message = nil
        next = nil
        guard plan.enabled else { return }

        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined && ask {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        guard !pending else { return }
        guard status == .authorized || status == .provisional else {
            message = status == .notDetermined ? "首次记录时请允许通知。" : "请在手表通知设置中允许「知息」发送提醒。"
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "喝水提醒"
        content.sound = .default
        if plan.timing == .afterDrink {
            guard let target, target > Date.now else { return }
            let date = Date(timeIntervalSince1970: ceil(target.timeIntervalSince1970))
            let existing = requests.first { $0.identifier == id }?.trigger as? UNCalendarNotificationTrigger
            if existing?.nextTriggerDate() != date {
                content.body = plan.intervalMinutes == 120 ? "距上次记录已满 2 小时，记得喝点水。" : "该休息一下，喝点水了。"
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
            let scheduled = await center.pendingNotificationRequests().first { $0.identifier == id }
            next = (scheduled?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            if next == nil { message = "未能安排提醒，请重新检查。" }
        } else {
            content.body = "到你设定的喝水时间了。"
            for minute in changes.add {
                let time = DateComponents(hour: minute / 60, minute: minute % 60)
                let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
                let key = HydrationReminderSchedule.identifier(for: minute)
                try await center.add(UNNotificationRequest(identifier: key, content: content, trigger: trigger))
            }
        }
    }
}

struct HydrationReminderView: View {
    @StateObject private var reminders = HydrationReminders.shared

    var body: some View {
        let plan = reminders.schedule
        List {
            Section {
                Toggle("喝水提醒", isOn: setting(\.enabled))
                    .accessibilityIdentifier("hydrationEnabled")
                if let message = reminders.message {
                    Text(message).font(.footnote)
                    if plan.enabled {
                        Button("重新检查") { reminders.update(ask: true) }
                    }
                } else if plan.enabled {
                    if plan.timing == .daily {
                        Text("每天 \(plan.dailyMinutes.count) 次").font(.footnote)
                    } else if let next = reminders.next {
                        Text("下次提醒 " + next.formatted(.dateTime.month().day().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                            .font(.footnote).foregroundStyle(.tint).accessibilityIdentifier("hydrationNext")
                    } else {
                        Text("记录一杯后开始计时").font(.footnote)
                    }
                }
            }
            Section {
                Picker("方式", selection: setting(\.timing)) {
                    Text("喝完再计时").tag(HydrationReminderSchedule.Timing.afterDrink)
                    Text("每天定时").tag(HydrationReminderSchedule.Timing.daily)
                }
                .accessibilityIdentifier("hydrationTiming")
                Picker("间隔", selection: setting(\.intervalMinutes)) {
                    ForEach(HydrationReminderSchedule.intervals, id: \.self) { minute in
                        Text("\(minute) 分钟").tag(minute)
                    }
                }
                .accessibilityIdentifier("hydrationInterval")
            } footer: {
                Text(plan.timing == .afterDrink
                     ? "每杯饮品都会重新计时。到点只提醒一次，超过截止时间会顺延到次日开始时。"
                     : "从开始时间提醒，按间隔重复。")
            }
            Section("提醒时段") {
                Picker("开始", selection: setting(\.startMinute)) {
                    ForEach(stride(from: 0, through: plan.endMinute, by: 30).map { $0 }, id: \.self) { minute in
                        Text(clock(minute)).tag(minute)
                    }
                }
                .accessibilityIdentifier("hydrationStart")
                Picker("截止", selection: setting(\.endMinute)) {
                    ForEach(stride(from: plan.startMinute, to: 1440, by: 30).map { $0 }, id: \.self) { minute in
                        Text(clock(minute)).tag(minute)
                    }
                }
                .accessibilityIdentifier("hydrationEnd")
            }
        }
        .disabled(reminders.busy)
        .navigationTitle("喝水提醒")
        .onAppear { reminders.update() }
    }

    private func setting<Value>(_ key: WritableKeyPath<HydrationReminderSchedule, Value>) -> Binding<Value> {
        Binding(get: { reminders.schedule[keyPath: key] }, set: { value in
            var updated = reminders.schedule
            updated[keyPath: key] = value
            reminders.update(updated, ask: updated.enabled)
        })
    }

    private func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}
#endif
