import Foundation
import XCTest
@testable import CalmCore

final class SleepRecordMergeTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 12, hour: 18))!
    }

    private func night(_ name: String, daysAgo: Int = 0, end: Date? = nil, hours: Double = 8,
                       complete: Bool = true, staged: Double = 1, conflict: Bool = false,
                       origin: Calendar? = nil) -> MainSleepSession {
        let wake = end ?? now.addingTimeInterval(-11 * 3600 - Double(daysAgo) * 86400)
        let duration = hours * 3600
        let known = duration * staged
        return MainSleepSession(
            day: (origin ?? calendar).startOfDay(for: wake), start: wake.addingTimeInterval(-duration),
            end: wake, asleepDuration: duration, awakeDuration: 0, stagedDuration: known,
            unobservedDuration: 0, awakeningCount: 0, sourceName: name,
            hasConflicts: conflict, hasObservedStateChanges: staged > 0, isComplete: complete,
            measuredStages: [.core: known * 0.58, .rem: known * 0.25, .deep: known * 0.17])
    }

    private func combine(_ watch: [MainSleepSession], _ phone: [MainSleepSession]) -> [MainSleepSession] {
        SleepRecordMerge.combine(watch: watch, phone: phone, now: now, calendar: calendar)
    }

    func testEmptyInputsAndMissingDatesDoNotRetainEarlierResults() {
        let local = night("腕上")
        let older = night("手机", daysAgo: 1)
        let oldest = night("早期", daysAgo: 2)
        XCTAssertEqual(combine([oldest, local], [older]).map(\.sourceName), ["腕上", "手机", "早期"])
        XCTAssertEqual(combine([local], []).map(\.sourceName), ["腕上"])
        XCTAssertEqual(combine([], [older]).map(\.sourceName), ["手机"])
        XCTAssertTrue(combine([], []).isEmpty)
    }

    func testEqualQualityPrefersWatchWithoutAddingMinutesOrChoosingTheHigherScore() throws {
        let local = night("相同来源", hours: 7)
        let peer = night("相同来源")
        XCTAssertNotEqual(SleepScore.evaluate(local).total, SleepScore.evaluate(peer).total)
        XCTAssertTrue(SleepRecordMerge.prefersWatch(local, over: peer))
        let result = SleepRecordMerge.selections(watch: [local, local], phone: [peer, local],
                                                now: now, calendar: calendar)
        XCTAssertEqual(result.count, 1)
        let selected = try XCTUnwrap(result.first)
        XCTAssertTrue(selected.fromWatch)
        XCTAssertEqual(selected.record.start, local.start)
        XCTAssertEqual(selected.record.asleepDuration, local.asleepDuration)
        XCTAssertEqual(selected.record.measuredStages, local.measuredStages)
        XCTAssertEqual(SleepScore.evaluate(selected.record).total, SleepScore.evaluate(local).total)
    }

    func testCompletePhoneNightReplacesIncompleteConflictingOrUnscorableWatchRecords() {
        let full = night("手机")
        var manual = night("手填")
        manual.isManual = true
        var fragmented = night("缺口")
        fragmented.hasNearbyFragments = true
        var ambiguous = night("分期重叠")
        ambiguous.ambiguousStageDuration = 3600
        for partial in [manual, fragmented, ambiguous, night("冲突", conflict: true),
                        night("不完整", complete: false), night("无分期", staged: 0)] {
            XCTAssertNil(SleepScore.evaluate(partial).total)
            XCTAssertFalse(SleepRecordMerge.prefersWatch(partial, over: full))
            let chosen = SleepRecordMerge.selections(watch: [partial], phone: [full], now: now, calendar: calendar)
            XCTAssertEqual(chosen.map(\.fromWatch), [false])
            XCTAssertEqual(chosen.map(\.record.sourceName), ["手机"])
            XCTAssertEqual(combine([full], [partial]).map(\.sourceName), ["手机"])
        }
    }

    func testPartialStagesCanImproveAnUnscorableNightWithoutInventingAScore() throws {
        let plain = night("只有时长", staged: 0)
        let partial = night("部分分期", staged: 0.5)
        let chosen = try XCTUnwrap(combine([plain], [partial]).first)
        XCTAssertEqual(chosen.sourceName, partial.sourceName)
        XCTAssertNil(SleepScore.evaluate(chosen).total)
    }

    func testMainSleepBeatsANapOnTheSameDayRegardlessOfArrivalOrder() {
        let main = night("主睡眠", staged: 0)
        let nap = night("午睡", end: now.addingTimeInterval(-3 * 3600), hours: 1)
        for records in [combine([nap], [main]), combine([main], [nap]), combine([nap, main], []),
                        combine([], [main, nap])] {
            XCTAssertEqual(records.map(\.sourceName), ["主睡眠"])
        }
        XCTAssertEqual(combine([nap], []).map(\.sourceName), ["午睡"])
    }

    func testWakeDayIsLocalEvenWhenThePhoneUsedAnotherTimeZone() throws {
        var origin = calendar
        origin.timeZone = TimeZone(secondsFromGMT: -7 * 3600)!
        var foreign = night("旅行", origin: origin)
        foreign.isNativeWatch = true
        foreign.longInterruptionDuration = 0
        foreign.sleepBoutConcentration = 1
        foreign.stageSpans = [.init(stage: .core, start: foreign.start, end: foreign.start.addingTimeInterval(60))]
        let local = night("本地")
        XCTAssertNotEqual(foreign.day, local.day)
        let normalized = try XCTUnwrap(combine([], [foreign]).first)
        XCTAssertEqual(normalized.day, local.day)
        XCTAssertEqual(normalized.start, foreign.start)
        XCTAssertEqual(normalized.end, foreign.end)
        XCTAssertEqual(normalized.stageSpans, foreign.stageSpans)
        XCTAssertEqual(normalized.sleepBoutConcentration, 1)
        XCTAssertTrue(normalized.isNativeWatch)
        XCTAssertEqual(combine([local], [foreign]).map(\.sourceName), ["本地"])
    }

    func testPartialCopyEndingBeforeMidnightDoesNotCreateAnExtraNight() {
        let midnight = calendar.startOfDay(for: now)
        let partial = night("未完成", end: midnight.addingTimeInterval(-60), hours: 3, complete: false)
        let full = night("完整", end: midnight.addingTimeInterval(60), hours: 3)
        let earlier = night("前一晚", daysAgo: 1)
        XCTAssertEqual(combine([partial], [full]).map(\.sourceName), ["完整"])
        XCTAssertEqual(combine([earlier, partial], [full]).map(\.sourceName), ["完整", "前一晚"])
        XCTAssertEqual(combine([earlier], [night("零点醒", end: midnight)]).map(\.sourceName), ["零点醒", "前一晚"])
    }

    func testWindowUsesTwentyFourLocalDatesIncludingTheDSTTransition() throws {
        var local = calendar
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let current = try XCTUnwrap(local.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12)))
        let today = local.startOfDay(for: current)
        let days = try (0...23).map { try XCTUnwrap(local.date(byAdding: .day, value: -$0, to: today)) }
        let rows = days.map { night("当日零点醒", end: $0) }
        let old = night("已超期", end: days[23].addingTimeInterval(-1))
        let future = night("未来", end: current.addingTimeInterval(1))
        let selected = SleepRecordMerge.combine(watch: [old, future], phone: rows, now: current, calendar: local)
        XCTAssertEqual(selected.map(\.day), days)
        XCTAssertTrue(selected.allSatisfy { $0.sourceName == "当日零点醒" })
    }
}
