import Foundation
import XCTest
@testable import CalmCore

final class PressureSleepTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return value
    }

    private var morning: Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 12, hour: 7))!
    }

    // With all other components at their anchors, REM shares 25%, 19%, 17.5%
    // and 10% yield six-component totals of 100, 96, 95 and 90 respectively.
    private func night(_ daysAgo: Int = 0, rem: Double = 0.25, hours: Double = 8,
                       shift: TimeInterval = 0, complete: Bool = true, manual: Bool = false) -> MainSleepSession {
        let end = calendar.date(byAdding: .day, value: -daysAgo, to: morning)!.addingTimeInterval(shift)
        let duration = hours * 3600
        return MainSleepSession(day: calendar.startOfDay(for: end), start: end.addingTimeInterval(-duration),
                                end: end, asleepDuration: duration, awakeDuration: 0, stagedDuration: duration,
                                unobservedDuration: 0, awakeningCount: 0, sourceName: "测试",
                                hasConflicts: false, hasObservedStateChanges: true, isComplete: complete,
                                isManual: manual, measuredStages: [.core: (0.83 - rem) * duration,
                                                                 .rem: rem * duration, .deep: 0.17 * duration])
    }

    private func context(_ nights: [MainSleepSession], secondsAfterWake: TimeInterval = 3600) -> PressureSleep {
        PressureSleep(records: nights, at: morning.addingTimeInterval(secondsAfterWake), calendar: calendar)
    }

    func testWakeMustPrecedePulseAndBeWithinTwentyHours() {
        XCTAssertNil(context([]).wake)
        XCTAssertNil(context([night()], secondsAfterWake: -1).score)
        XCTAssertEqual(context([night()], secondsAfterWake: 0).score, 100)
        XCTAssertEqual(context([night()], secondsAfterWake: 20 * 3600).score, 100)
        let stale = context([night()], secondsAfterWake: 20 * 3600 + 1)
        XCTAssertNil(stale.wake)
        XCTAssertNil(stale.score)
        XCTAssertFalse(stale.isComparable)
        XCTAssertFalse(stale.isBelowUsual)
    }

    func testUnscorableLatestMainSleepBlocksFallbackButShortNapDoesNot() {
        let previous = night(1, shift: 6 * 3600)
        var missingDetail = night()
        missingDetail.ambiguousStageDuration = 3600
        for latest in [night(manual: true), night(complete: false), missingDetail] {
            let result = context([previous, latest])
            XCTAssertEqual(result.wake, latest.end)
            XCTAssertNil(result.score)
            XCTAssertFalse(result.isComparable)
            XCTAssertFalse(result.isBelowUsual)
        }
        let afterNap = context([night(hours: 1), previous])
        XCTAssertEqual(afterNap.wake, previous.end)
        XCTAssertEqual(afterNap.score, 100)
    }

    func testHistoryUsesDistinctScorableWakeDatesInPreviousTwentyOneDays() {
        let six = (1...6).map { night($0) }
        let records = six + [night(rem: 0.10), night(1), night(2, shift: -3600),
                             night(7, manual: true), night(8, complete: false), night(22), night(-1)]
        let building = context(records)
        XCTAssertEqual(building.score, 90)
        XCTAssertEqual(building.comparisonNights, 6)
        XCTAssertNil(building.typical)
        XCTAssertFalse(building.isComparable)
        XCTAssertFalse(building.isBelowUsual)
        let complete = context(records + [night(21, shift: -5 * 3600)])
        XCTAssertEqual(complete.comparisonNights, 7)
        XCTAssertEqual(complete.typical, 100)
        XCTAssertTrue(complete.isComparable)
        XCTAssertTrue(complete.isBelowUsual)
    }

    func testBelowUsualRequiresBothLowerQuartileAndFivePointMargin() {
        let high = (1...7).map { night($0) }
        let close = context(high + [night(rem: 0.19)])
        XCTAssertEqual(close.score, 96)
        XCTAssertFalse(close.isBelowUsual)
        let lower = context(high + [night(rem: 0.175)])
        XCTAssertEqual(lower.score, 95)
        XCTAssertTrue(lower.isBelowUsual)
        let variable = [night(1, rem: 0.10), night(2, rem: 0.175)] + (3...7).map { night($0) }
        let equalToQuartile = context(variable + [night(rem: 0.175)])
        XCTAssertEqual(equalToQuartile.typical, 100)
        XCTAssertFalse(equalToQuartile.isBelowUsual)
        // With eight nights Q1 moves from 95 to the midpoint between 95 and 100.
        XCTAssertTrue(context(variable + [night(8), night(rem: 0.175)]).isBelowUsual)
    }

    func testMedianAndLookbackStayAnchoredToWakeDayWhenPulseIsAfterMidnight() {
        let history = (1...3).map { night($0, rem: 0.10) }
            + [night(4, rem: 0.175), night(5, rem: 0.19), night(6), night(7), night(21)]
        let result = context(history + [night()], secondsAfterWake: 18 * 3600)
        XCTAssertEqual(result.comparisonNights, 8)
        XCTAssertEqual(result.typical, 95.5)
        XCTAssertEqual(result.score, 100)
        XCTAssertFalse(result.isBelowUsual)
    }

    func testConflictingDuplicateScoresAreExcludedRegardlessOfInputOrder() {
        let records = (1...7).map { night($0) } + [night(1, rem: 0.10), night()]
        XCTAssertEqual(context(records).comparisonNights, 6)
        XCTAssertEqual(context(records), context(Array(records.reversed())))
        XCTAssertNil(context(records + [night(rem: 0.10)]).score)
    }
}
