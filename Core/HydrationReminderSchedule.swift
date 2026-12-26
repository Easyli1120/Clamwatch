import Foundation

struct HydrationReminderSchedule: Codable, Equatable, Sendable {
    var enabled = false
    var startMinute = 9 * 60
    var endMinute = 19 * 60
    var intervalMinutes = 120

    enum Timing: String, Codable, Sendable { case afterDrink, daily }
    // Missing on v1 schedules. Preserve the window when switching to the new two-hour default.
    var savedTiming: Timing? = .afterDrink
    var timing: Timing {
        get { savedTiming ?? .afterDrink }
        set { savedTiming = newValue }
    }

    static func restored(from data: Data?) -> Self {
        if let data, let saved = try? JSONDecoder().decode(Self.self, from: data), saved.isValid {
            if saved.savedTiming != nil { return saved }
            return Self(enabled: true, startMinute: saved.startMinute, endMinute: saved.endMinute)
        }
        return Self(enabled: true)
    }

    static let nextID = "hydration.afterDrink"
    static let intervals = [30, 60, 90, 120, 180, 240]
    private static let prefix = "hydration.daily."

    var isValid: Bool {
        (0..<1440).contains(startMinute) && (0..<1440).contains(endMinute)
            && startMinute <= endMinute && Self.intervals.contains(intervalMinutes)
    }

    func nextReminder(after lastDrink: Date?, now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard enabled, timing != .daily, isValid, let lastDrink, lastDrink <= now else { return nil }
        let due = lastDrink.addingTimeInterval(TimeInterval(intervalMinutes * 60))
        func at(_ minute: Int, on day: Date) -> Date? {
            calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
        }
        guard let start = at(startMinute, on: due), let end = at(endMinute, on: due) else { return nil }
        let planned: Date
        if due > end {
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: due),
                  let morning = at(startMinute, on: tomorrow) else { return nil }
            planned = morning
        } else {
            planned = max(due, start)
        }
        // Do not replay a delivered reminder when the app is opened or the journal is reloaded.
        return planned > now ? planned : nil
    }

    var dailyMinutes: [Int] {
        guard isValid else { return [] }
        return Array(stride(from: startMinute, through: endMinute, by: intervalMinutes))
    }

    static func identifier(for minute: Int) -> String { prefix + String(minute) }

    func changes(pending identifiers: [String]) -> (add: [Int], remove: [String]) {
        let own = Set(identifiers.filter { $0.hasPrefix(Self.prefix) })
        let desired = enabled && timing == .daily ? dailyMinutes : []
        let add = desired.filter { !own.contains(Self.identifier(for: $0)) }
        let remove = own.subtracting(desired.map(Self.identifier)).sorted()
        return (add, remove)
    }
}
