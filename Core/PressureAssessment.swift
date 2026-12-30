import Foundation

/// Context for a pair of readings. It never assigns a probability to a person's mental state.
struct PressureAssessment: Sendable {
    enum State: Equatable, Sendable {
        case waiting, collecting, notRepeated, waking
        case missingHRV, insufficientHRV, discordant, missingSleep, poorSleep, jointChange
    }

    let pulse: PulseEstimate
    let previousReferenceValue: Int?
    let sleep: PressureSleep
    let hrv: TimedValue?
    let reference: HRVReference?
    let hrvLow: Bool
    let state: State
    var shouldNotify: Bool { state == .jointChange }

    init(sedentary: [TimedValue], hrv readings: [TimedValue], nights: [MainSleepSession],
         now: Date = .now, calendar: Calendar = .current) {
        let sleepIntervals = nights.filter { !$0.isManual && $0.start < $0.end && $0.start <= now }.map {
            DateInterval(start: $0.start, end: $0.end.addingTimeInterval(30 * 60))
        }
        let excluded = PressureExclusions(sleepIntervals)
        let estimate = PulseEstimate(sedentary: sedentary, now: now, calendar: calendar,
                                     excludingHistory: { excluded.overlaps(from: $0, to: $0) })
        pulse = estimate
        // Reconstruct the previous display from authorized samples only. Keep it
        // separate from the current estimate, sleep context and notification path.
        if estimate.state == .stale, let last = estimate.measuredAt,
           now.timeIntervalSince(last) < PulseEstimate.previousLimit,
           !excluded.overlaps(from: last.addingTimeInterval(-18 * 60), to: now) {
            previousReferenceValue = PulseEstimate(sedentary: sedentary, now: last, calendar: calendar,
                excludingHistory: { excluded.overlaps(from: $0, to: $0) }).relativeLoad
        } else {
            previousReferenceValue = nil
        }
        let anchor = estimate.recentBPM == nil ? now : estimate.measuredAt ?? now
        let start = anchor.addingTimeInterval(-18 * 60)
        let context = PressureSleep(records: nights, at: anchor, calendar: calendar)
        sleep = context

        // Do not borrow a lower SDNN from earlier in the day, a different source or a prior night.
        let confirmation = Self.compareSDNN(readings, source: estimate.recentBPM == nil ? nil : estimate.source,
                                            start: start, anchor: anchor, now: now,
                                            excluded: excluded, calendar: calendar)
        hrv = confirmation?.sample
        reference = confirmation?.range
        hrvLow = confirmation?.low == true

        // Guard the complete observation window, including sleep after the last pulse.
        if excluded.overlaps(from: start, to: now) {
            state = .waking
        } else if estimate.recentBPM == nil {
            state = .waiting
        } else if estimate.referenceBPM == nil || estimate.coveredWindows < 3 || estimate.highThreshold == nil {
            state = .collecting
        } else if !estimate.repeatedHigh {
            state = .notRepeated
        } else if hrv == nil {
            state = .missingHRV
        } else if reference == nil {
            state = .insufficientHRV
        } else if !hrvLow {
            state = .discordant
        } else if !context.isComparable {
            state = .missingSleep
        } else if context.isBelowUsual {
            state = .poorSleep
        } else {
            state = .jointChange
        }
    }

    static func isFreshHRV(_ date: Date, at now: Date) -> Bool {
        date <= now && now.timeIntervalSince(date) < 20 * 60
    }

    private struct Comparison {
        let sample: TimedValue
        let range: HRVReference?
        let low: Bool
    }

    private static func compareSDNN(_ values: [TimedValue], source: String?, start: Date, anchor: Date,
                                    now: Date, excluded: PressureExclusions, calendar: Calendar) -> Comparison? {
        guard let source, !source.isEmpty else { return nil }
        let valid = values.filter {
            !$0.isManual && $0.source == source && $0.date <= now && $0.value.isFinite && $0.value > 0
        }
        guard let latest = valid.map(\.date).max(), latest > start, isFreshHRV(latest, at: now),
              latest.timeIntervalSince(anchor) <= 6 * 60 else { return nil }

        func eligible(_ sample: TimedValue) -> Bool {
            guard let duration = sample.duration, duration.isFinite, duration > 0 else { return false }
            return !excluded.overlaps(from: sample.date.addingTimeInterval(-duration), to: sample.date)
        }
        let candidates = valid.filter { $0.date == latest }
        guard let reading = candidates.first, eligible(reading),
              reading.date.addingTimeInterval(-(reading.duration ?? 0)) >= start,
              candidates.allSatisfy({ $0.value == reading.value && $0.duration == reading.duration })
        else { return nil }
        // Exclude the complete current window from history, including when it crosses midnight.
        let past = valid.filter { $0.date < start && eligible($0) }
        guard let range = HRVReference(reading: reading, samples: past, calendar: calendar) else {
            return Comparison(sample: reading, range: nil, low: false)
        }
        // A non-low contemporaneous reading of comparable length vetoes a low-only interpretation.
        let cutoff = min(range.lower, range.center * 0.8)
        let groups = Dictionary(grouping: valid.filter { $0.date > start }, by: \.date)
        let low = groups.values.allSatisfy { group in
            guard let sample = group.first, group.allSatisfy({ $0 == sample }),
                  let length = sample.duration, let current = reading.duration,
                  sample.date.addingTimeInterval(-length) >= start,
                  abs(length - current) <= current * 0.2, eligible(sample) else { return false }
            return sample.value < cutoff
        }
        return Comparison(sample: reading, range: range, low: low)
    }
}

/// Merge sleep and post-wake intervals once before filtering a month of readings.
private struct PressureExclusions {
    private let spans: [DateInterval]

    init(_ intervals: [DateInterval]) {
        var joined: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = joined.last, interval.start <= last.end {
                if interval.end > last.end { joined[joined.count - 1].end = interval.end }
            } else {
                joined.append(interval)
            }
        }
        spans = joined
    }

    func overlaps(from start: Date, to end: Date) -> Bool {
        var lo = 0
        var hi = spans.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if spans[mid].end <= start { lo = mid + 1 } else { hi = mid }
        }
        return lo < spans.count && spans[lo].start <= end
    }
}
