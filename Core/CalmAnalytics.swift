import Foundation

struct TimedValue: Equatable, Sendable {
    let date: Date
    let value: Double
    // Context is used for like-for-like SDNN and sedentary pulse comparisons. It stays in memory.
    var source: String?
    var duration: TimeInterval?
    var isManual = false
}

enum SignalKind: String, CaseIterable, Sendable {
    case hrv, quietHeartRate, restingHeartRate

    var label: String {
        switch self {
        case .hrv: "心率变异性"
        case .quietHeartRate: "安静时心率"
        case .restingHeartRate: "静息心率"
        }
    }

    var unit: String { self == .hrv ? "ms" : "次/分" }

    // Display thresholds are an app convention for reading personal trends.
    fileprivate var relativeThreshold: Double { self == .hrv ? 0.20 : 0.10 }
}

enum SignalBand: String, Sendable {
    case belowUsual, usual, aboveUsual

    var label: String {
        switch self {
        case .belowUsual: "低于平时"
        case .usual: "接近平时"
        case .aboveUsual: "高于平时"
        }
    }
}

struct SignalReading: Sendable {
    let sample: TimedValue
    let kind: SignalKind
    let baseline: Double?
    let baselineDays: Int

    var band: SignalBand? {
        guard let baseline else { return nil }
        if sample.value < baseline * (1 - kind.relativeThreshold) { return .belowUsual }
        if sample.value > baseline * (1 + kind.relativeThreshold) { return .aboveUsual }
        return .usual
    }

    var isElevatedLoad: Bool { kind == .hrv ? band == .belowUsual : band == .aboveUsual }
}

struct SignalDay: Identifiable, Sendable {
    let date: Date
    let median: Double?
    let count: Int

    var id: Date { date }
}

struct SignalReport: Sendable {
    let median: Double?
    let previousMedian: Double?
    let observedDays: Int
    let previousObservedDays: Int
    let sampleCount: Int

    var delta: Double? {
        guard let median, let previousMedian else { return nil }
        return median - previousMedian
    }
}

struct SignalAnalysis: Sendable {
    let kind: SignalKind
    private let calendar: Calendar
    private let today: Date
    private let samplesByDay: [Date: [TimedValue]]
    private let dailyMedians: [Date: Double]
    private let lastSample: TimedValue?

    init(samples: [TimedValue], kind: SignalKind, now: Date = Date(), calendar: Calendar = .current) {
        self.kind = kind
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        let valid = samples
            .filter { $0.date <= now && $0.value.isFinite && $0.value > 0 }
            .sorted { $0.date < $1.date }
        lastSample = valid.last
        samplesByDay = Dictionary(grouping: valid) { calendar.startOfDay(for: $0.date) }
        dailyMedians = samplesByDay.compactMapValues { median($0.map(\.value)) }
    }

    var latest: SignalReading? {
        guard let lastSample else { return nil }
        let baseline = reference(forDay: calendar.startOfDay(for: lastSample.date))
        return SignalReading(sample: lastSample, kind: kind, baseline: baseline.value, baselineDays: baseline.days)
    }

    var hrvReference: HRVReference? {
        guard kind == .hrv, let lastSample else { return nil }
        return HRVReference(reading: lastSample, samples: samplesByDay.values.flatMap { $0 }, calendar: calendar)
    }

    func readings(on date: Date) -> [SignalReading] {
        let day = calendar.startOfDay(for: date)
        let baseline = reference(forDay: day)
        return (samplesByDay[day] ?? []).reversed().map {
            SignalReading(sample: $0, kind: kind, baseline: baseline.value, baselineDays: baseline.days)
        }
    }

    // Daily medians weight each observed day equally, even if sample counts differ.
    private func reference(forDay day: Date) -> (value: Double?, days: Int) {
        guard let start = calendar.date(byAdding: .day, value: -30, to: day) else { return (nil, 0) }
        let values = dailyMedians.compactMap { date, value in date >= start && date < day ? value : nil }
        return (values.count >= 7 ? median(values) : nil, values.count)
    }

    func days(_ count: Int) -> [SignalDay] { days(count, endingOn: today) }

    private func days(_ count: Int, endingOn end: Date) -> [SignalDay] {
        guard count > 0 else { return [] }
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: end) else { return nil }
            return SignalDay(date: day, median: dailyMedians[day], count: samplesByDay[day]?.count ?? 0)
        }
    }

    func report(days count: Int) -> SignalReport {
        let current = days(count)
        let previousEnd = current.first.flatMap { calendar.date(byAdding: .day, value: -1, to: $0.date) }
        let previous = previousEnd.map { days(count, endingOn: $0) } ?? []
        let values = current.compactMap(\.median)
        let previousValues = previous.compactMap(\.median)
        return SignalReport(median: median(values), previousMedian: median(previousValues),
                            observedDays: values.count, previousObservedDays: previousValues.count,
                            sampleCount: current.reduce(0) { $0 + $1.count })
    }

}

func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let middle = sorted.count / 2
    guard sorted.count.isMultiple(of: 2) else { return sorted[middle] }
    return sorted[middle - 1] / 2 + sorted[middle] / 2
}

enum SleepSummary {
    // Callers pass asleep stages only. Overlapping sources/stages count once.
    static func duration(in window: DateInterval, asleep: [DateInterval]) -> TimeInterval? {
        let clipped = asleep.compactMap { interval -> DateInterval? in
            let start = max(interval.start, window.start)
            let end = min(interval.end, window.end)
            return start < end ? DateInterval(start: start, end: end) : nil
        }.sorted { $0.start < $1.start }
        guard var span = clipped.first else { return nil }
        var total: TimeInterval = 0
        for interval in clipped.dropFirst() {
            if interval.start <= span.end {
                span.end = max(span.end, interval.end)
            } else {
                total += span.duration
                span = interval
            }
        }
        return total + span.duration
    }
}
