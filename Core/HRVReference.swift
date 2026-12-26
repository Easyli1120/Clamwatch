import Foundation

extension Calendar {
    func localMinute(_ date: Date) -> Int {
        let parts = dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// An empirical range for the time of an actual SDNN reading, never a synthetic measurement.
struct HRVReference: Equatable, Sendable {
    let dayCount: Int
    let lower: Double
    let center: Double
    let upper: Double

    init?(reading: TimedValue, samples: [TimedValue], calendar: Calendar = .current) {
        guard !reading.isManual, let source = reading.source, !source.isEmpty,
              let duration = reading.duration, duration.isFinite, duration > 0,
              reading.value.isFinite, reading.value > 0 else { return nil }
        let day = calendar.startOfDay(for: reading.date)
        guard let start = calendar.date(byAdding: .day, value: -30, to: day) else { return nil }
        let minute = calendar.localMinute(reading.date)
        var byTime: [Date: Set<Double>] = [:]
        for sample in samples where sample.date >= start && sample.date < day {
            guard !sample.isManual, sample.source == source, sample.value.isFinite, sample.value > 0,
                  let length = sample.duration, abs(length - duration) <= duration * 0.2 else { continue }
            let gap = abs(calendar.localMinute(sample.date) - minute)
            guard min(gap, 1440 - gap) <= 120 else { continue }
            byTime[sample.date, default: []].insert(sample.value)
        }
        var byDay: [Date: [Double]] = [:]
        for (time, values) in byTime where values.count == 1 {
            if let value = values.first { byDay[calendar.startOfDay(for: time), default: []].append(value) }
        }
        let days = byDay.values.compactMap(median).sorted()
        guard days.count >= 7 else { return nil }
        func quantile(_ fraction: Double) -> Double {
            let position = fraction * Double(days.count - 1)
            let index = Int(position)
            return days[index] + (days[index + 1] - days[index]) * (position - Double(index))
        }
        dayCount = days.count
        lower = quantile(0.25)
        center = quantile(0.5)
        upper = quantile(0.75)
    }
}
