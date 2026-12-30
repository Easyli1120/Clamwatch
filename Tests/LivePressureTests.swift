import Foundation
import XCTest
@testable import CalmCore

final class LivePressureTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private var desk: Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 12, hour: 15))!
    }

    private func reading(_ value: Double, at offset: TimeInterval = 0, day: Int = 0,
                         duration: TimeInterval? = nil) -> TimedValue {
        TimedValue(date: desk.addingTimeInterval(offset - Double(day) * 86400),
                   value: value, source: "Watch", duration: duration)
    }

    private func baseline(_ values: [Double] = [64, 66, 68, 70, 72, 74, 76]) -> [TimedValue] {
        values.enumerated().map { reading($0.element, day: $0.offset + 1) }
    }

    private var high: [TimedValue] {
        baseline() + [reading(92, at: -720), reading(91, at: -360), reading(90)]
    }

    private func sdnn(_ latest: Double = 30) -> [TimedValue] {
        let history = (1...7).map { reading(45 + Double($0), at: -60, day: $0, duration: 60) }
        return history + [reading(latest, at: -60, duration: 60)]
    }

    private func nights(hours: Double = 8, wakeOffset: TimeInterval = -8 * 3600) -> [MainSleepSession] {
        (0...7).map { day in
            let end = desk.addingTimeInterval(day == 0 ? wakeOffset : -8 * 3600 - Double(day) * 86400)
            let length = (day == 0 ? hours : 8) * 3600
            return MainSleepSession(day: calendar.startOfDay(for: end), start: end.addingTimeInterval(-length),
                                    end: end, asleepDuration: length, awakeDuration: 0, stagedDuration: length,
                                    unobservedDuration: 0, awakeningCount: 0, sourceName: "测试",
                                    hasConflicts: false, hasObservedStateChanges: true, isComplete: true,
                                    measuredStages: [.core: length * 0.58, .rem: length * 0.25, .deep: length * 0.17])
        }
    }

    private func assess(_ pulse: [TimedValue]? = nil, hrv: [TimedValue]? = nil,
                        sleep: [MainSleepSession]? = nil, after: TimeInterval = 0) -> PressureAssessment {
        PressureAssessment(sedentary: pulse ?? high, hrv: hrv ?? sdnn(), nights: sleep ?? nights(),
                           now: desk.addingTimeInterval(after), calendar: calendar)
    }

    // Check the display and the independent notification decision for every scenario.
    private func check(_ assessment: PressureAssessment, _ decision: PressureAssessment.State,
                       _ display: LivePressure.State, available: Bool = true, after: TimeInterval = 0,
                       file: StaticString = #filePath, line: UInt = #line) {
        let live = LivePressure(assessment: assessment, now: desk.addingTimeInterval(after))
        XCTAssertEqual(live.state, display, file: file, line: line)
        XCTAssertEqual(live.hasEstimate, available, file: file, line: line)
        XCTAssertEqual(live.measuredAt, assessment.pulse.measuredAt, file: file, line: line)
        XCTAssertEqual(assessment.state, decision, file: file, line: line)
        XCTAssertEqual(assessment.shouldNotify, decision == .jointChange, file: file, line: line)
    }

    func testOneReadingDescribesPulseWithoutConfirmingLoadEvenWithLowSDNN() {
        check(assess(baseline() + [reading(70)], hrv: []), .collecting, .steady)
        check(assess(baseline() + [reading(62)], hrv: []), .collecting, .lower)
        check(assess(baseline() + [reading(78)], hrv: []), .collecting, .rising)
        let isolated = assess(baseline() + [reading(100)])
        XCTAssertEqual(isolated.pulse.coveredWindows, 1)
        XCTAssertTrue(isolated.hrvLow)
        check(isolated, .collecting, .rising)
    }

    func testPulseDisplayMustCrossBothQuartileAndTenPercentLimits() {
        for bpm in [63.0, 77.0] {
            check(assess(baseline() + [reading(bpm)]), .collecting, .steady)
        }
        let wide = baseline([45, 50, 60, 70, 80, 90, 95])
        check(assess(wide + [reading(50)]), .collecting, .steady)
        check(assess(wide + [reading(90)]), .collecting, .steady)
        check(assess(wide + [reading(49)]), .collecting, .lower)
        check(assess(wide + [reading(91)]), .collecting, .rising)
    }

    func testPulseDisplayDoesNotDependOnOtherRecords() {
        check(assess(baseline() + [reading(72)], hrv: [], sleep: []), .collecting, .steady)
        check(assess(hrv: [], sleep: []), .missingHRV, .highPulse)
    }

    func testRepeatedHighPulseAloneCannotProduceJointChange() {
        check(assess(hrv: []), .missingHRV, .highPulse)
        check(assess(hrv: Array(sdnn().dropFirst())), .insufficientHRV, .highPulse)
        check(assess(hrv: sdnn(50)), .discordant, .highPulse)
        check(assess(sleep: []), .missingSleep, .highPulse)
        check(assess(sleep: nights(hours: 4)), .poorSleep, .sleep)
        check(assess(), .jointChange, .elevated)
    }

    func testRecentWakePausesTheEstimate() {
        check(assess(sleep: nights(wakeOffset: -1200)), .waking, .waking, available: false)
    }

    func testCachedSDNNExpiresForBothJointChangeAndSleepAdvice() {
        let early = Array(sdnn().dropLast()) + [reading(30, at: -1020, duration: 60)]
        let normal = assess(hrv: early)
        let short = assess(hrv: early, sleep: nights(hours: 4))
        let before = desk.addingTimeInterval(179)
        let expiry = desk.addingTimeInterval(180)
        XCTAssertEqual(LivePressure(assessment: normal, now: before).state, .elevated)
        XCTAssertEqual(LivePressure(assessment: short, now: before).state, .sleep)
        for cached in [normal, short] {
            XCTAssertEqual(LivePressure(assessment: cached, now: expiry).state, .highPulse)
        }
    }

    func testNoPulseOrFewerThanSevenHistoricalDaysCannotGiveAnEstimate() {
        check(assess([]), .waiting, .noReading, available: false)
        check(assess([reading(90)]), .collecting, .learning, available: false)
        check(assess(Array(high.dropFirst())), .collecting, .learning, available: false)
    }

    func testExpiredSDNNLeavesThePulseVisibleWithoutANotification() {
        let early = Array(sdnn().dropLast()) + [reading(30, at: -1020, duration: 60)]
        check(assess(hrv: early, after: 179), .jointChange, .elevated, after: 179)
        check(assess(hrv: early, after: 180), .missingHRV, .highPulse, after: 180)
    }

    func testDisplayRechecksFreshnessEvenWhenUsingAnEarlierAssessment() {
        let cached = assess()
        XCTAssertEqual(LivePressure(assessment: cached, now: desk.addingTimeInterval(-1)).state, .noReading)
        XCTAssertEqual(LivePressure(assessment: cached, now: desk.addingTimeInterval(300)).state, .elevated)
        XCTAssertEqual(LivePressure(assessment: cached, now: desk.addingTimeInterval(900)).state, .stale)
        check(assess(after: 899), .jointChange, .elevated, after: 899)
        check(assess(after: 900), .waiting, .stale, available: false, after: 900)
    }

    func testReferenceUsesPersonalMedianBeforeHRVAndNeverChangesAlerts() {
        for (bpm, expected) in [(70.0, 50), (77, 60), (63, 40), (72, 53), (26, 0), (120, 100)] {
            let result = assess(baseline() + [reading(bpm)], hrv: [], sleep: [])
            let live = LivePressure(assessment: result, now: desk)
            XCTAssertEqual(live.referenceValue, expected)
            XCTAssertFalse(live.isPrevious)
            XCTAssertFalse(result.shouldNotify)
        }
        XCTAssertEqual(LivePressure(assessment: assess(), now: desk).referenceValue,
                       LivePressure(assessment: assess(hrv: []), now: desk).referenceValue)
    }

    func testPreviousValueExpiresWithoutBecomingCurrentOrTriggeringAlerts() {
        let current = assess()
        for age: TimeInterval in [899, 900, 7199, 7200, 86400] {
            let now = desk.addingTimeInterval(age)
            let result = assess(after: age)
            for assessment in [result, current] {
                let live = LivePressure(assessment: assessment, now: now)
                XCTAssertEqual(live.isPrevious, age >= 900 && age < 7200)
                XCTAssertEqual(live.hasEstimate, age < 900)
                XCTAssertEqual(live.referenceValue, age < 7200 ? 79 : nil)
                XCTAssertEqual(live.measuredAt, desk)
            }
            if age >= 900 {
                XCTAssertNil(result.pulse.recentBPM)
                XCTAssertFalse(result.shouldNotify)
            }
        }
    }

    func testReferenceAbsentWithoutBaselineAndAcrossSleepOrClockRollback() {
        for delay: TimeInterval in [0, 1800] {
            let time = desk.addingTimeInterval(delay)
            for result in [assess([], after: delay), assess([reading(78)], after: delay),
                           assess(sleep: nights(wakeOffset: -1200), after: delay)] {
                XCTAssertNil(LivePressure(assessment: result, now: time).referenceValue)
            }
        }
        XCTAssertNil(LivePressure(assessment: assess(), now: desk.addingTimeInterval(-1)).referenceValue)
        // The last pulse predates a short sleep that ended over 48 minutes ago.
        let intervening = nights(hours: 0.25, wakeOffset: 1200)
        let later = assess(sleep: intervening, after: 6000)
        XCTAssertEqual(later.state, .waiting)
        XCTAssertNil(LivePressure(assessment: later, now: desk.addingTimeInterval(6000)).referenceValue)
    }

    func testSamplingIntervalUsesOnlyUniqueSameSourceAutomaticSDNN() throws {
        let valid = [0, -600, -1500, -10000].map { reading(46, at: Double($0)) }
        var manual = reading(45, at: -40)
        manual.isManual = true
        let invalid = [manual, reading(42, at: 20), reading(40, day: 8), reading(0, at: -110),
                       reading(43, at: -400), reading(44, at: -400),
                       TimedValue(date: desk.addingTimeInterval(-20), value: 40, source: "Other")]
        let result = try XCTUnwrap(HRVSamplingInterval(samples: valid + valid + invalid, now: desk))
        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(result.typicalSeconds, 900)
        XCTAssertNil(HRVSamplingInterval(samples: Array(valid.prefix(3)), now: desk))
        XCTAssertNil(HRVSamplingInterval(samples: valid + [TimedValue(date: desk, value: 48, source: "Other")], now: desk))
    }
}
