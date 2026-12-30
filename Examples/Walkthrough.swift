import Foundation

/// Reproduce the README examples using synthetic samples and the app's Core sources.
@main
enum Walkthrough {
    static func mismatch(_ name: String) -> Never {
        FileHandle.standardError.write(Data("演示失败，\(name)与 README 算例不符。\n".utf8))
        exit(1)
    }

    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
        }

        // Eight comparable dates followed by one new sedentary reading, without HRV.
        let now = at(14, 15)
        let pulse = [63.0, 71, 61, 68, 77, 62, 74, 64, 72].enumerated().map { offset, bpm in
            TimedValue(date: at(6 + offset, 15), value: bpm, source: "demo")
        }
        let assessment = PressureAssessment(sedentary: pulse, hrv: [], nights: [], now: now, calendar: calendar)
        let live = LivePressure(assessment: assessment, now: now)
        guard let baseline = assessment.pulse.referenceBPM, baseline == 66,
              let current = assessment.pulse.recentBPM, current == 72,
              let value = live.referenceValue, value == 59, live.shortTitle == "平稳",
              !assessment.shouldNotify else { mismatch("压力参考") }

        // Start with raw intervals so the demo exercises aggregation as well as scoring.
        let segments: [(SleepRecordStage, Int)] = [(.core, 192), (.awake, 48), (.rem, 120), (.deep, 120)]
        var cursor = at(13, 23)
        let records = segments.map { stage, minutes in
            let end = cursor.addingTimeInterval(TimeInterval(minutes * 60))
            defer { cursor = end }
            return SleepRecord(interval: DateInterval(start: cursor, end: end), stage: stage,
                               sourceID: "demo", sourceName: "演示", isManual: false)
        }
        let window = DateInterval(start: at(13, 21), end: at(14, 9))
        guard let night = MainSleepSessions.sleepRecords(records, observed: window, calendar: calendar).first,
              night.asleepDuration == 432 * 60 else { mismatch("睡眠时长") }
        let score = SleepScore.evaluate(night)
        let points = [score.duration, score.longInterruptions, score.continuity,
                      score.actualSleep, score.rem, score.deep].compactMap { $0?.points }
        guard let total = score.total, total == 72, points == [100, 20, 71, 90, 100, 53] else {
            mismatch("睡眠评分")
        }

        let lastDrink = at(14, 17, 1)
        let plan = HydrationReminderSchedule.restored(from: nil)
        guard let next = plan.nextReminder(after: lastDrink, now: lastDrink, calendar: calendar),
              next == at(15, 9) else { mismatch("饮水提醒") }

        if CommandLine.arguments.dropFirst().first == "--json" {
            let iso = ISO8601DateFormatter()
            let keys = ["duration", "longInterruptions", "continuity", "actualSleep", "rem", "deep"]
            let result: [String: [String: Any]] = [
                "pressure": ["baselineBPM": baseline, "currentBPM": current, "value": value, "status": live.shortTitle],
                "sleep": ["total": total, "components": Dictionary(uniqueKeysWithValues: zip(keys, points))],
                "hydration": ["lastDrink": iso.string(from: lastDrink), "nextReminder": iso.string(from: next)]
            ]
            let data = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
            print(String(decoding: data, as: UTF8.self))
        } else {
            func clock(_ date: Date) -> String {
                String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
            }
            let labels = ["时长", "长中断", "连续性", "实际睡眠占比", "REM 占比", "深睡占比"]
            let parts = zip(labels, points).map { "\($0) \($1)" }.joined(separator: "，")
            print("知息 · 模拟数据")
            print("静止心率  平时 \(Int(baseline))，现在 \(Int(current)) 次/分 → 压力参考 \(value) · \(live.shortTitle)")
            print("睡眠评分  \(total) 分（\(parts)）")
            print("饮水提醒  \(clock(lastDrink)) 记录 → 次日 \(clock(next)) 提醒")
        }
    }
}
