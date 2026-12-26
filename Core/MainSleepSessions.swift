import Foundation

enum SleepRecordStage: String, Codable, Hashable, Sendable {
    case awake, unspecified, core, deep, rem

    var isStagedSleep: Bool { self == .core || self == .deep || self == .rem }
}

struct SleepRecord: Sendable {
    let interval: DateInterval
    let stage: SleepRecordStage
    let sourceID: String
    let sourceName: String
    let isManual: Bool
    var isNativeWatch = false

    static func isNativeWatchSource(bundleID: String, productType: String?, deviceModel: String?) -> Bool {
        guard bundleID.lowercased().hasPrefix("com.apple.") else { return false }
        let product = productType?.lowercased() ?? ""
        let model = deviceModel?.lowercased() ?? ""
        return product.hasPrefix("watch") || model == "watch" || model.hasPrefix("apple watch")
    }
}

struct MainSleepSession: Identifiable, Codable, Sendable {
    struct StageSpan: Equatable, Sendable {
        let stage: SleepRecordStage
        let start: Date
        var end: Date
    }

    // Keep the detailed timeline local. Only the existing summary travels to the watch.
    private enum CodingKeys: String, CodingKey {
        case day, start, end, asleepDuration, awakeDuration, stagedDuration, unobservedDuration
        case awakeningCount, sourceName, hasConflicts, hasObservedStateChanges, isComplete
        case hasNearbyFragments, isNativeWatch, isManual, ambiguousStageDuration, ambiguousSleepWakeDuration
        case measuredStages, longInterruptionDuration, sleepBoutConcentration
    }

    let day: Date
    let start: Date
    let end: Date
    let asleepDuration: TimeInterval
    let awakeDuration: TimeInterval
    let stagedDuration: TimeInterval
    let unobservedDuration: TimeInterval
    let awakeningCount: Int // Retained for v1.2 phone/watch snapshot compatibility.
    let sourceName: String
    let hasConflicts: Bool
    let hasObservedStateChanges: Bool
    let isComplete: Bool
    var hasNearbyFragments = false
    var isNativeWatch = false
    var isManual = false
    var ambiguousStageDuration: TimeInterval = 0
    var ambiguousSleepWakeDuration: TimeInterval = 0
    var measuredStages: [SleepRecordStage: TimeInterval] = [:]
    // Optional so a v1.2 phone/watch cache can still be read before fresh HealthKit samples arrive.
    var longInterruptionDuration: TimeInterval?
    var sleepBoutConcentration: Double?
    var stageSpans: [StageSpan] = []

    var id: Date { day }
    var isMainSleep: Bool { asleepDuration >= 2 * 3600 }
    // An ambiguous overnight record still deserves its own date and explanation.
    var couldBeMainSleep: Bool { asleepDuration + ambiguousSleepWakeDuration >= 2 * 3600 }
    var stageDurations: [SleepRecordStage: TimeInterval] {
        var result = measuredStages
        if isComplete && continuityAvailable && unobservedDuration < 0.001 && abs(stagedDuration - asleepDuration) < 0.001 {
            if result[.awake] == nil { result[.awake] = 0 }
            if ambiguousStageDuration < 0.001 {
                for stage: SleepRecordStage in [.rem, .core, .deep] where result[stage] == nil { result[stage] = 0 }
            }
        }
        return result
    }
    var hasSignificantGap: Bool { hasNearbyFragments || unobservedDuration > 15 * 60 }
    var continuityAvailable: Bool {
        !isManual && hasObservedStateChanges && !hasConflicts && !hasSignificantGap && stagedDuration >= asleepDuration * 0.9
    }
}

enum MainSleepSessions {
    // sleepRecords returns one record per wake day, newest first. Every date stays selectable.
    static func preferredRecord(in records: [MainSleepSession]) -> MainSleepSession? {
        records.first(where: \.couldBeMainSleep) ?? records.first
    }

    // Each source describes a separate timeline. Pick one source for a sleep, never add devices together.
    static func build(_ records: [SleepRecord], observed: DateInterval,
                      calendar: Calendar = .current) -> [MainSleepSession] {
        sleepRecords(records, observed: observed, calendar: calendar).filter(\.isMainSleep)
    }

    static func sleepRecords(_ records: [SleepRecord], observed: DateInterval,
                             calendar: Calendar = .current) -> [MainSleepSession] {
        let eligible = records.filter {
            $0.interval.end > observed.start && $0.interval.start < observed.end
                && $0.interval.duration > 0
        }
        // User-entered and device-observed intervals remain separate even under the same writer.
        let sources = Dictionary(grouping: eligible) { ($0.isManual ? "manual:" : "auto:") + $0.sourceID }
        var candidates: [MainSleepSession] = []
        for id in sources.keys.sorted() {
            let rows = sources[id]!
            // Explicit awake intervals can bridge a long awakening. Only an unknown gap splits sessions.
            var spans: [DateInterval] = []
            for record in rows.sorted(by: { $0.interval.start < $1.interval.start }) {
                let clipped = DateInterval(start: max(observed.start, record.interval.start),
                                           end: min(observed.end, record.interval.end))
                if let previous = spans.last, clipped.start.timeIntervalSince(previous.end) <= 3600.001 {
                    spans[spans.count - 1].end = max(previous.end, clipped.end)
                } else {
                    spans.append(clipped)
                }
            }
            var sourceNights: [MainSleepSession] = []
            for span in spans {
                let asleep = rows.filter { $0.stage != .awake && $0.interval.end > span.start && $0.interval.start < span.end }
                if let first = asleep.map(\.interval.start).min(), let last = asleep.map(\.interval.end).max() {
                    let bed = DateInterval(start: max(span.start, first), end: min(span.end, last))
                    if let night = summarize(rows, span: bed, observed: observed, calendar: calendar) {
                        sourceNights.append(night)
                    }
                }
            }
            let main = sourceNights.indices.filter { sourceNights[$0].isMainSleep }
            for (left, right) in zip(main, main.dropFirst()) {
                if sourceNights[right].start.timeIntervalSince(sourceNights[left].end) <= 4 * 3600,
                   sourceNights[right].end.timeIntervalSince(sourceNights[left].start) <= 16 * 3600 {
                    sourceNights[left].hasNearbyFragments = true
                    sourceNights[right].hasNearbyFragments = true
                }
            }
            candidates.append(contentsOf: sourceNights)
        }

        let days = Dictionary(grouping: candidates, by: \.day)
        return days.keys.sorted(by: >).compactMap { day in
            let all = days[day]!
            let nights = all.sorted {
                if $0.couldBeMainSleep != $1.couldBeMainSleep { return $0.couldBeMainSleep }
                if $0.asleepDuration != $1.asleepDuration { return $0.asleepDuration > $1.asleepDuration }
                if $0.isManual != $1.isManual { return !$0.isManual }
                if $0.start != $1.start { return $0.start < $1.start }
                return $0.sourceName < $1.sourceName
            }
            guard var longest = nights.first else { return nil }
            if longest.isManual, let recorded = nights.first(where: {
                let overlap = min($0.end, longest.end).timeIntervalSince(max($0.start, longest.start))
                return !$0.isManual && ($0.couldBeMainSleep || !longest.couldBeMainSleep)
                    && overlap >= 0.75 * min($0.end.timeIntervalSince($0.start), longest.end.timeIntervalSince(longest.start))
            }) { longest = recorded }
            // An independent, complete sleep interval can establish duration when this device disagrees on sleep vs wake.
            if longest.hasConflicts, let recorded = nights.first(where: {
                let overlap = min($0.end, longest.end).timeIntervalSince(max($0.start, longest.start))
                return !$0.isManual && $0.isMainSleep && $0.isComplete && !$0.hasConflicts && !$0.hasSignificantGap
                    && overlap >= 0.75 * longest.end.timeIntervalSince(longest.start)
            }) { longest = recorded }
            // For the same sleep, prefer observed watch stages to an app's long unclassified interval.
            if let native = nights.first(where: {
                let overlap = min($0.end, longest.end).timeIntervalSince(max($0.start, longest.start))
                let eligibleLength = $0.isMainSleep || !longest.isMainSleep || longest.stagedDuration == 0
                return !$0.isManual && $0.isNativeWatch && !$0.hasConflicts && !$0.hasSignificantGap
                    && $0.stagedDuration > 0 && eligibleLength
                    && overlap >= 0.75 * $0.end.timeIntervalSince($0.start)
            }) { return native }
            // Prefer detailed data from the same sleep if it covers at least three quarters of the longest record.
            return nights.first {
                let overlap = min($0.end, longest.end).timeIntervalSince(max($0.start, longest.start))
                return ($0.isMainSleep || !longest.isMainSleep) && $0.continuityAvailable
                    && $0.asleepDuration >= longest.asleepDuration * 0.75
                    && overlap >= 0.75 * $0.end.timeIntervalSince($0.start)
            } ?? longest
        }
    }

    private static func summarize(_ rows: [SleepRecord], span: DateInterval, observed: DateInterval,
                                  calendar: Calendar) -> MainSleepSession? {
        // Sweep interval boundaries once. Identical samples can overlap without adding extra minutes.
        var changes: [Date: [SleepRecordStage: Int]] = [:]
        for row in rows {
            let start = max(span.start, row.interval.start)
            let end = min(span.end, row.interval.end)
            guard end > start else { continue }
            changes[start, default: [:]][row.stage, default: 0] += 1
            changes[end, default: [:]][row.stage, default: 0] -= 1
        }
        var active: [SleepRecordStage: Int] = [:]
        var asleep: TimeInterval = 0
        var staged: TimeInterval = 0
        var awake: TimeInterval = 0
        var awakeRun: TimeInterval = 0
        var longInterruptions: TimeInterval = 0
        var sleepRun: TimeInterval = 0
        var squaredSleepRuns: Double = 0
        var awakenings = 0
        var stageOverlap: TimeInterval = 0
        var sleepWakeOverlap: TimeInterval = 0
        var observedStates: Set<SleepRecordStage> = []
        var measured: [SleepRecordStage: TimeInterval] = [:]
        var spans: [MainSleepSession.StageSpan] = []
        func recordStage(_ stage: SleepRecordStage, from start: Date, to end: Date) {
            if let last = spans.last, last.stage == stage, last.end == start {
                spans[spans.count - 1].end = end
            } else {
                spans.append(.init(stage: stage, start: start, end: end))
            }
        }
        // Two representations of one transition can differ by fractions of a millisecond.
        var edges: [Date] = []
        for date in changes.keys.sorted() {
            if let previous = edges.last, date.timeIntervalSince(previous) <= 0.001 {
                for (stage, delta) in changes[date]! { changes[previous, default: [:]][stage, default: 0] += delta }
            } else {
                edges.append(date)
            }
        }
        func endAwakeRun() {
            if (awakeRun * 1000).rounded() > 60_000 { longInterruptions += awakeRun }
            awakeRun = 0
        }
        for (start, end) in zip(edges, edges.dropFirst()) {
            for (stage, delta) in changes[start]! { active[stage, default: 0] += delta }
            let duration = end.timeIntervalSince(start)
            let detailed = active.filter { $0.key.isStagedSleep && $0.value > 0 }.keys
            let hasSleep = !detailed.isEmpty || active[.unspecified, default: 0] > 0
            let hasWake = active[.awake, default: 0] > 0
            if hasSleep && hasWake { sleepWakeOverlap += duration }
            if hasWake && !hasSleep {
                recordStage(.awake, from: start, to: end)
                squaredSleepRuns += sleepRun * sleepRun
                sleepRun = 0
                awake += duration
                observedStates.insert(.awake)
                let before = awakeRun
                awakeRun += duration
                if before <= 5 * 60 && awakeRun > 5 * 60 { awakenings += 1 }
            } else {
                endAwakeRun()
                if hasSleep && !hasWake {
                    asleep += duration
                    // Unknown intervals add no sleep. Only a confirmed awakening separates sleep bouts.
                    sleepRun += duration
                    if !detailed.isEmpty {
                        staged += duration
                        if detailed.count == 1, let phase = detailed.first {
                            recordStage(phase, from: start, to: end)
                            observedStates.insert(phase)
                            measured[phase, default: 0] += duration
                        } else {
                            stageOverlap += duration
                        }
                    }
                }
            }
        }
        squaredSleepRuns += sleepRun * sleepRun
        endAwakeRun()
        guard asleep > 0 || sleepWakeOverlap > 0, let source = rows.first else { return nil }
        let wakeIntervals = rows.filter { $0.stage == .awake }.map(\.interval)
        var first = span.start
        for interval in wakeIntervals.sorted(by: { $0.end > $1.end })
            where first.timeIntervalSince(interval.end) <= 0.001 && interval.start < first {
            first = max(observed.start, interval.start)
        }
        var last = span.end
        for interval in wakeIntervals.sorted(by: { $0.start < $1.start })
            where interval.start.timeIntervalSince(last) <= 0.001 && interval.end > last {
            last = min(observed.end, interval.end)
        }
        let recordedAwake = awake + span.start.timeIntervalSince(first) + last.timeIntervalSince(span.end)
        if first < span.start { spans.insert(.init(stage: .awake, start: first, end: span.start), at: 0) }
        if last > span.end { recordStage(.awake, from: span.end, to: last) }
        if recordedAwake > 0.001 { measured[.awake] = recordedAwake }
        let unknown = span.duration - asleep - awake
        return MainSleepSession(day: calendar.startOfDay(for: span.end), start: span.start, end: span.end,
                                asleepDuration: asleep, awakeDuration: awake, stagedDuration: staged,
                                unobservedDuration: unknown > 0.001 ? unknown : 0, awakeningCount: awakenings,
                                sourceName: source.sourceName, hasConflicts: sleepWakeOverlap > 5 * 60,
                                hasObservedStateChanges: observedStates.count >= 2,
                                isComplete: span.start.timeIntervalSince(observed.start) > 3600
                                    && observed.end.timeIntervalSince(span.end) >= 30 * 60,
                                isNativeWatch: source.isNativeWatch, isManual: source.isManual,
                                ambiguousStageDuration: stageOverlap, ambiguousSleepWakeDuration: sleepWakeOverlap,
                                measuredStages: measured, longInterruptionDuration: longInterruptions,
                                sleepBoutConcentration: asleep > 0 ? min(1, sqrt(squaredSleepRuns) / asleep) : nil,
                                stageSpans: spans)
    }
}
