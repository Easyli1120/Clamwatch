import Foundation

/// Within-person comparison of sedentary heart rate. It does not measure emotional stress.
/// Input is filtered for HKHeartRateMotionContext.sedentary by HealthSignalReader.
struct PulseEstimate: Sendable, Equatable {
    enum State: Equatable, Sendable {
        case noSamples, stale, building, available(Int)
    }

    private(set) var state: State = .noSamples
    private(set) var measuredAt: Date?
    private(set) var source: String?
    private(set) var recentBPM: Double?
    private(set) var sampleCount = 0
    private(set) var comparisonDays = 0
    private(set) var referenceBPM: Double?
    private(set) var lowerBPM: Double?
    private(set) var upperBPM: Double?
    private(set) var highThreshold: Double?
    private(set) var repeatedHigh = false
    private(set) var weekendReference: Bool?
    private(set) var coveredWindows = 0

    static let minimumDays = 7
    private static let window: TimeInterval = 360
    static let freshness: TimeInterval = 900
    static let previousLimit: TimeInterval = 2 * 3600

    // Display scale only. 50 is this person's median, not the population median
    // or a probability. Alert decisions never depend on the displayed number.
    var relativeLoad: Int? {
        guard case .available = state, let recentBPM, let referenceBPM,
              referenceBPM.isFinite, referenceBPM > 0, recentBPM.isFinite else { return nil }
        let change = (recentBPM - referenceBPM) / referenceBPM
        return Int(min(100, max(0, 50 + 100 * change)).rounded())
    }

    private struct SampleKey: Hashable {
        let source: String?
        let date: Date
    }

    init(sedentary samples: [TimedValue], now: Date = .now, calendar: Calendar = .current,
         excludingHistory: (Date) -> Bool = { _ in false }) {
        // Preserve conflicts until the end so a third duplicate cannot reinstate a bad sample.
        var unique: [SampleKey: Double] = [:]
        for sample in samples where !sample.isManual && sample.date <= now && sample.value.isFinite && sample.value > 0 {
            let key = SampleKey(source: sample.source, date: sample.date)
            if let prior = unique[key], prior != sample.value { unique[key] = .nan }
            else { unique[key] = sample.value }
        }
        let valid = unique.filter { $0.value.isFinite }
        guard let (latest, lastBPM) = valid.max(by: { lhs, rhs in
            if lhs.key.date != rhs.key.date { return lhs.key.date < rhs.key.date }
            return (lhs.key.source ?? "") < (rhs.key.source ?? "")
        }) else { return }
        measuredAt = latest.date
        source = latest.source
        guard now.timeIntervalSince(latest.date) < Self.freshness else { state = .stale; return }

        let day = calendar.startOfDay(for: latest.date)
        let start = calendar.date(byAdding: .day, value: -30, to: day) ?? day
        let target = calendar.localMinute(latest.date)
        var windows = [[Double]](repeating: [], count: 3)
        var history: [Date: [Int: [Double]]] = [:]
        for (key, bpm) in valid where key.source == latest.source {
            let age = latest.date.timeIntervalSince(key.date)
            if age < 3 * Self.window {
                windows[Int(age / Self.window)].append(bpm)
                continue
            }
            guard key.date >= start, key.date < day else { continue }
            let minute = calendar.localMinute(key.date)
            let gap = abs(minute - target)
            guard min(gap, 1440 - gap) <= 120, !excludingHistory(key.date) else { continue }
            history[calendar.startOfDay(for: key.date), default: [:]][minute / 6, default: []].append(bpm)
        }
        let current = median(windows[0]) ?? lastBPM
        recentBPM = current
        sampleCount = windows[0].count
        let medians = windows.compactMap(median)
        coveredWindows = medians.count
        let weekend = calendar.isDateInWeekend(latest.date)
        let matched = history.filter { calendar.isDateInWeekend($0.key) == weekend }
        if matched.count >= Self.minimumDays {
            history = matched
            weekendReference = weekend
        }
        comparisonDays = history.count
        guard history.count >= Self.minimumDays else { state = .building; return }

        // Every date contributes one unit of weight, divided equally among its occupied bins.
        let distribution = DayWeightedPulse(history)
        let lower = distribution.quantile(0.25)
        let center = distribution.quantile(0.5)
        let upper = distribution.quantile(0.75)
        lowerBPM = lower
        referenceBPM = center
        upperBPM = upper
        state = .available(distribution.percentile(of: current))

        // Tukey's upper inner fence is descriptive. The 10% floor and three-window
        // confirmation are conservative product rules, not clinical cutoffs.
        guard upper > lower else { return }
        let threshold = max(upper + 1.5 * (upper - lower), center * 1.1)
        highThreshold = threshold
        repeatedHigh = coveredWindows == 3 && lastBPM > threshold && medians.allSatisfy { $0 > threshold }
    }

    var nearBaseline: Bool {
        guard let recentBPM, let referenceBPM else { return false }
        return abs(recentBPM - referenceBPM) <= referenceBPM * 0.10
    }

    var label: String {
        switch state {
        case .noSamples: return "暂无静止心率"
        case .stale: return "等待新读数"
        case .building: return "正在积累记录"
        case .available:
            if repeatedHigh { return "多次偏高" }
            if nearBaseline { return "接近平时" }
            return "本次对比"
        }
    }
}

private struct DayWeightedPulse {
    private let points: [(bpm: Double, weight: Double)]
    private let total: Double

    init(_ days: [Date: [Int: [Double]]]) {
        var bins: [(bpm: Double, weight: Double)] = []
        for groups in days.values {
            let weight = 1 / Double(groups.count)
            for value in groups.values.compactMap(median) { bins.append((value, weight)) }
        }
        points = bins.sorted { $0.bpm == $1.bpm ? $0.weight < $1.weight : $0.bpm < $1.bpm }
        total = Double(days.count)
    }

    // At an exact boundary, average the two adjacent observations as for an even median.
    func quantile(_ fraction: Double) -> Double {
        let target = fraction * total
        var sum = 0.0
        for (index, point) in points.enumerated() {
            sum += point.weight
            if abs(sum - target) < 1e-10, index + 1 < points.count {
                return (point.bpm + points[index + 1].bpm) / 2
            }
            if sum > target { return point.bpm }
        }
        return points.last!.bpm
    }

    func percentile(of bpm: Double) -> Int {
        var rank = 0.0
        for point in points where point.bpm <= bpm {
            rank += point.weight * (point.bpm == bpm ? 0.5 : 1)
        }
        return Int((100 * rank / total).rounded())
    }
}

#if DEBUG && targetEnvironment(simulator)
extension PulseEstimate {
    static var sampleReadings: [TimedValue] {
        let time = Date.now.addingTimeInterval(-70)
        return [63, 71, 61, 68, 77, 62, 74, 64, 72].enumerated().map { index, bpm in
            TimedValue(date: Calendar.current.date(byAdding: .day, value: index - 8, to: time)!, value: bpm, source: "fixture")
        }
    }
}
#endif
