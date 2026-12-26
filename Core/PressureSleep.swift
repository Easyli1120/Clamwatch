import Foundation

/// Sleep context for a particular heart-rate observation, not a measure of stress.
struct PressureSleep: Equatable, Sendable {
    private(set) var score: Int?
    private(set) var typical: Double?
    private(set) var comparisonNights = 0
    private(set) var isBelowUsual = false
    private(set) var wake: Date?
    var isComparable: Bool { score != nil && typical != nil }

    init(records: [MainSleepSession], at time: Date, calendar: Calendar = .current) {
        let ended = records.filter { $0.couldBeMainSleep && $0.end <= time }
        guard let latest = ended.map(\.end).max(), time.timeIntervalSince(latest) <= 20 * 3600 else { return }
        wake = latest

        // Select the most recent main sleep before checking completeness. A missing
        // score for this sleep must never be replaced with a previous night's score.
        let day = calendar.startOfDay(for: latest)
        let byDay = Dictionary(grouping: ended) { calendar.startOfDay(for: $0.end) }
        score = Self.dayScore(byDay[day] ?? [])
        guard let score, let start = calendar.date(byAdding: .day, value: -21, to: day) else { return }
        let scores = byDay.compactMap { date, nights -> Double? in
            guard start <= date, date < day, let total = Self.dayScore(nights) else { return nil }
            return Double(total)
        }.sorted()
        comparisonNights = scores.count
        guard scores.count >= 7, let center = median(scores) else { return }
        typical = center

        // Each wake date has one vote. Average adjacent scores at an exact quartile
        // boundary, as in the pulse comparison. Five points is a product guardrail.
        let index = scores.count / 4
        let lower = scores.count.isMultiple(of: 4) ? (scores[index - 1] + scores[index]) / 2 : scores[index]
        isBelowUsual = Double(score) < lower && center - Double(score) >= 5
    }

    private static func dayScore(_ nights: [MainSleepSession]) -> Int? {
        guard let end = nights.map(\.end).max() else { return nil }
        // Identical copies count once. Conflicting summaries with the same wake time
        // cannot be resolved by the order in which they arrived.
        let totals = Set(nights.filter { $0.end == end }.map { SleepScore.evaluate($0).total })
        return totals.count == 1 ? (totals.first ?? nil) : nil
    }
}
