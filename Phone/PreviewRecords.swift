#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Local screenshots with no HealthKit writes or WatchConnectivity traffic.
enum PreviewRecords {
    static let enabled = ProcessInfo.processInfo.environment["ZHIXI_PREVIEW"] == "1"

    static func signals(_ kind: SignalKind) -> [TimedValue] {
        if kind == .quietHeartRate { return PulseEstimate.sampleReadings }
        let base = Date.now.addingTimeInterval(-700)
        return [49, 48, 33, 55, 45, 37, 52, 42, 54.2].enumerated().map { index, value in
            let date = Calendar.current.date(byAdding: .day, value: index - 8, to: base)!
            return TimedValue(date: date, value: kind == .hrv ? value : value * 0.3 + 48,
                              source: "fixture", duration: 60)
        }
    }

    static func nights() -> PhoneSleepSnapshot {
        let now = Date.now
        let today = Calendar.current.startOfDay(for: now)
        let wake = today.addingTimeInterval(7.5 * 3600)
        let end = wake < now.addingTimeInterval(-3600) ? wake : wake.addingTimeInterval(-86400)
        var rows: [SleepRecord] = []
        for offset in 0...8 {
            var cursor = end.addingTimeInterval(-Double(offset) * 86400 - 8 * 3600)
            let spans: [(SleepRecordStage, Int)] = [
                (.core, 30), (.deep, 45), (.core, 16), (.rem, 25), (.awake, 6),
                (.core, 48), (.deep, 35), (.core, 32), (.rem, 31), (.awake, 4),
                (.core, 54), (.rem, 24), (.core, 48), (.rem, 40), (.core, 42 - offset * 4)
            ]
            for (stage, minutes) in spans {
                let next = cursor.addingTimeInterval(Double(minutes) * 60)
                rows.append(SleepRecord(interval: DateInterval(start: cursor, end: next), stage: stage,
                                        sourceID: "fixture", sourceName: "模拟数据", isManual: false))
                cursor = next
            }
        }
        let window = DateInterval(start: now.addingTimeInterval(-11 * 86400), end: now)
        return PhoneSleepSnapshot(generatedAt: now, records: MainSleepSessions.sleepRecords(rows, observed: window), message: nil)
    }
}
#endif
