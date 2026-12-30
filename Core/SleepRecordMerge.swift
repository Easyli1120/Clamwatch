import Foundation

/// Select one intact summary per local wake date. The phone and watch may
/// contain two copies of the same HealthKit samples.
enum SleepRecordMerge {
    struct Selection: Sendable {
        let record: MainSleepSession
        let fromWatch: Bool
    }

    static func combine(watch: [MainSleepSession], phone: [MainSleepSession],
                        now: Date, calendar: Calendar = .current) -> [MainSleepSession] {
        selections(watch: watch, phone: phone, now: now, calendar: calendar).map(\.record)
    }

    static func selections(watch: [MainSleepSession], phone: [MainSleepSession],
                           now: Date, calendar: Calendar = .current) -> [Selection] {
        let today = calendar.startOfDay(for: now)
        guard let firstDay = calendar.date(byAdding: .day, value: -23, to: today) else { return [] }
        func candidates(_ nights: [MainSleepSession], fromWatch: Bool) -> [Selection] {
            nights.compactMap { night in
                guard night.start < night.end, night.end >= firstDay, night.end <= now,
                      night.asleepDuration > 0 || night.ambiguousSleepWakeDuration > 0 else { return nil }
                let day = calendar.startOfDay(for: night.end)
                return Selection(record: normalized(night, day: day), fromWatch: fromWatch)
            }
        }

        let records = candidates(watch, fromWatch: true) + candidates(phone, fromWatch: false)
        var chosen = [Selection]()
        for candidate in records.sorted(by: preferred) {
            guard !chosen.contains(where: { sameNight($0.record, candidate.record) }) else { continue }
            chosen.append(candidate)
        }
        return chosen.sorted { $0.record.day > $1.record.day }
    }

    static func prefersWatch(_ watch: MainSleepSession, over phone: MainSleepSession) -> Bool {
        preferred(Selection(record: watch, fromWatch: true), Selection(record: phone, fromWatch: false))
    }

    private static func preferred(_ lhs: Selection, _ rhs: Selection) -> Bool {
        let a = lhs.record, b = rhs.record
        let left = quality(a), right = quality(b)
        if left != right { return left > right }
        if lhs.fromWatch != rhs.fromWatch { return lhs.fromWatch }
        if a.asleepDuration != b.asleepDuration { return a.asleepDuration > b.asleepDuration }
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        return a.sourceName < b.sourceName
    }

    // Compare evidence, never the number of points awarded for a night's sleep.
    private static func quality(_ night: MainSleepSession) -> (Int, Int, Int, Int, Int) {
        let main = night.isMainSleep ? 2 : (night.couldBeMainSleep ? 1 : 0)
        let complete = night.isComplete && !night.hasConflicts && !night.hasSignificantGap
        let score = SleepScore.evaluate(night)
        let stages = night.stagedDuration > night.ambiguousStageDuration
        let detail = score.total != nil ? 3 : (stages ? (night.continuityAvailable ? 2 : 1) : 0)
        return (main, complete ? 1 : 0, night.isManual ? 0 : 1, detail, score.availableCount)
    }

    private static func sameNight(_ a: MainSleepSession, _ b: MainSleepSession) -> Bool {
        if a.day == b.day { return true }
        // Partial copies can end on opposite sides of midnight. Reuse the
        // overlap rule from MainSleepSessions to avoid counting that sleep twice.
        let overlap = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
        let shorter = min(a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start))
        return overlap >= 0.75 * shorter
    }

    private static func normalized(_ night: MainSleepSession, day: Date) -> MainSleepSession {
        guard night.day != day else { return night }
        return MainSleepSession(
            day: day, start: night.start, end: night.end, asleepDuration: night.asleepDuration,
            awakeDuration: night.awakeDuration, stagedDuration: night.stagedDuration,
            unobservedDuration: night.unobservedDuration, awakeningCount: night.awakeningCount,
            sourceName: night.sourceName, hasConflicts: night.hasConflicts,
            hasObservedStateChanges: night.hasObservedStateChanges, isComplete: night.isComplete,
            hasNearbyFragments: night.hasNearbyFragments, isNativeWatch: night.isNativeWatch,
            isManual: night.isManual, ambiguousStageDuration: night.ambiguousStageDuration,
            ambiguousSleepWakeDuration: night.ambiguousSleepWakeDuration, measuredStages: night.measuredStages,
            longInterruptionDuration: night.longInterruptionDuration, sleepBoutConcentration: night.sleepBoutConcentration,
            stageSpans: night.stageSpans)
    }
}
