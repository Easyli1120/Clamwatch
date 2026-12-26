import Foundation

struct LowHRVNotice: Equatable, Sendable {
    let episodeID: Date
    let sample: TimedValue
    let baseline: Double
}

struct LowHRVMonitor: Codable, Equatable, Sendable {
    struct Episode: Codable, Equatable, Sendable {
        let id: Date
        var lastLowAt: Date
        var delivered = false
    }

    let enabledAt: Date
    private(set) var cursor: Date
    private(set) var episode: Episode?

    init(enabledAt: Date) {
        self.enabledAt = enabledAt
        cursor = enabledAt
    }

    mutating func consume(_ samples: [TimedValue], now: Date = .now,
                          calendar: Calendar = .current) -> LowHRVNotice? {
        let valid = samples.filter { $0.date <= now && $0.value.isFinite && $0.value > 0 }
        guard let newest = valid.map(\.date).max(), newest >= cursor else { return nil }
        if newest == cursor, episode?.delivered != false { return nil }

        // Only a real, unambiguous SDNN reading can open or close an episode.
        // Repeated identical records count once, including in the historical baseline.
        let unique = Dictionary(grouping: valid, by: \.date).values.compactMap { group -> TimedValue? in
            guard let first = group.first, group.allSatisfy({ $0.value == first.value }) else { return nil }
            return first
        }
        let analysis = SignalAnalysis(samples: unique, kind: .hrv, now: now, calendar: calendar)
        let newDays = Set(unique.lazy.filter { [cursor] in $0.date > cursor }
            .map { calendar.startOfDay(for: $0.date) })
        for day in newDays.sorted() {
            for reading in analysis.readings(on: day).reversed() where reading.sample.date > cursor {
                guard let band = reading.band else { continue }
                if band == .belowUsual {
                    let date = reading.sample.date
                    if episode == nil { episode = Episode(id: date, lastLowAt: date) }
                    else { episode?.lastLowAt = date }
                } else {
                    episode = nil
                }
            }
        }
        cursor = newest

        // Only a still-visible, fresh low at the end of the batch can produce a notification.
        // Re-reading a failed delivery is safe; no health values are persisted in the cursor.
        guard let episode, !episode.delivered, episode.lastLowAt == cursor,
              now.timeIntervalSince(cursor) <= 2 * 3600,
              let reading = analysis.latest, reading.sample.date == cursor,
              reading.band == .belowUsual, let baseline = reading.baseline else { return nil }
        return LowHRVNotice(episodeID: episode.id, sample: reading.sample, baseline: baseline)
    }

    mutating func markDelivered(episodeID: Date) {
        guard episode?.id == episodeID else { return }
        episode?.delivered = true
    }
}
