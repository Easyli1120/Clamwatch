import Foundation
import XCTest
@testable import CalmCore

final class PressureAssessmentTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return value
    }

    // An afternoon at a desk, eight hours after waking. All times are synthetic.
    private var desk: Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 12, hour: 15))!
    }

    private func sample(_ value: Double, _ offset: Int, day: Int = 0, duration: Double? = nil,
                        source: String = "Watch", manual: Bool = false) -> TimedValue {
        TimedValue(date: desk.addingTimeInterval(Double(offset - day * 86400)), value: value,
                   source: source, duration: duration, isManual: manual)
    }

    private var pulseHistory: [TimedValue] {
        [58.0, 60, 62, 64, 66, 68, 70].enumerated().map { sample($0.element, 0, day: $0.offset + 1) }
    }

    private var elevated: [TimedValue] {
        [sample(88, -720), sample(87, -360), sample(86, 0)]
    }

    private var hrvHistory: [TimedValue] {
        [44.0, 46, 48, 50, 52, 54, 56].enumerated().map {
            sample($0.element, -60, day: $0.offset + 1, duration: 60)
        }
    }

    private var low: TimedValue { sample(35, -60, duration: 60) }

    private func sleep(ending end: Date, hours: Double = 8, manual: Bool = false) -> MainSleepSession {
        let duration = hours * 3600
        return MainSleepSession(day: calendar.startOfDay(for: end), start: end.addingTimeInterval(-duration),
                                end: end, asleepDuration: duration, awakeDuration: 0, stagedDuration: duration,
                                unobservedDuration: 0, awakeningCount: 0, sourceName: "测试",
                                hasConflicts: false, hasObservedStateChanges: true, isComplete: true,
                                isManual: manual, measuredStages: [.core: duration * 0.58, .rem: duration * 0.25,
                                                                  .deep: duration * 0.17])
    }

    private var nights: [MainSleepSession] {
        (0...7).map { sleep(ending: desk.addingTimeInterval(-8 * 3600 - Double($0) * 86400)) }
    }

    private func assess(pulse: [TimedValue]? = nil, hrv: [TimedValue]? = nil,
                        sleep: [MainSleepSession]? = nil, after seconds: Int = 0) -> PressureAssessment {
        PressureAssessment(sedentary: pulse ?? (pulseHistory + elevated), hrv: hrv ?? (hrvHistory + [low]),
                           nights: sleep ?? nights,
                           now: desk.addingTimeInterval(Double(seconds)), calendar: calendar)
    }

    private func reject(_ result: PressureAssessment, _ state: PressureAssessment.State,
                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(result.state, state, file: file, line: line)
        XCTAssertFalse(result.shouldNotify, file: file, line: line)
    }

    func testOfficeJointChangeRequiresMatchingSignalsAndComparableSleep() {
        let result = assess()
        XCTAssertEqual(result.pulse.referenceBPM, 64)
        XCTAssertEqual(result.pulse.highThreshold, 80)
        XCTAssertEqual(result.pulse.coveredWindows, 3)
        XCTAssertTrue(result.pulse.repeatedHigh)
        XCTAssertEqual(result.hrv, low)
        XCTAssertEqual(result.reference?.center, 50)
        XCTAssertEqual(result.reference?.lower, 47)
        XCTAssertTrue(result.hrvLow)
        XCTAssertEqual(result.sleep.score, 100)
        XCTAssertEqual(result.sleep.comparisonNights, 7)
        XCTAssertTrue(result.sleep.isComparable)
        XCTAssertFalse(result.sleep.isBelowUsual)
        XCTAssertEqual(result.state, .jointChange)
        XCTAssertTrue(result.shouldNotify)
    }

    func testNoticeShowsActualSDNNAndUsesItsTimeForIdentity() throws {
        let enabled = desk.addingTimeInterval(-3600)
        let notice = try XCTUnwrap(PressureNotice(assessment: assess(), enabledAt: enabled, now: desk))
        XCTAssertEqual(notice.pulseDate, desk)
        XCTAssertEqual(notice.hrvDate, low.date)
        XCTAssertEqual(notice.title, "压力可能偏高")
        let lines = notice.body.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        let first = try XCTUnwrap(lines.first)
        XCTAssertTrue(first.contains(low.date.formatted(date: .omitted, time: .shortened)))
        XCTAssertTrue(first.contains("实测 HRV 35 ms"))
        XCTAssertTrue(lines.last?.contains("静止心率持续偏高") == true)
        XCTAssertTrue(notice.identifier.hasPrefix("pressure-"))

        let newerPulse = assess(pulse: pulseHistory + elevated + [sample(90, 60)], after: 60)
        let repeated = try XCTUnwrap(PressureNotice(assessment: newerPulse, enabledAt: enabled,
                                                     now: desk.addingTimeInterval(60)))
        XCTAssertNotEqual(repeated.pulseDate, notice.pulseDate)
        XCTAssertEqual(repeated.identifier, notice.identifier)
        let newerHRV = assess(hrv: hrvHistory + [sample(35, -30, duration: 60)])
        let next = try XCTUnwrap(PressureNotice(assessment: newerHRV, enabledAt: enabled, now: desk))
        XCTAssertNotEqual(next.identifier, notice.identifier)
    }

    func testNoticeRequiresJointChangeAndAtLeastOneMeasurementAfterEnabling() {
        let enabled = desk.addingTimeInterval(-3600)
        for blocked in [assess(pulse: pulseHistory + [sample(92, 0)]), assess(hrv: []),
                        assess(hrv: hrvHistory + [sample(35, -60, duration: 60, manual: true)]),
                        assess(sleep: []), assess(sleep: nights + [sleep(ending: desk, hours: 0.5)])] {
            XCTAssertNil(PressureNotice(assessment: blocked, enabledAt: enabled, now: desk))
        }
        let pair = assess()
        XCTAssertNotNil(PressureNotice(assessment: pair, enabledAt: low.date, now: desk))
        XCTAssertNil(PressureNotice(assessment: pair, enabledAt: desk, now: desk))
        XCTAssertNil(PressureNotice(assessment: pair, enabledAt: desk.addingTimeInterval(1), now: desk))
        let later = desk.addingTimeInterval(60)
        let newHRV = assess(hrv: hrvHistory + [sample(35, 60, duration: 60)], after: 60)
        XCTAssertNotNil(PressureNotice(assessment: newHRV, enabledAt: desk, now: later))
        XCTAssertNil(PressureNotice(assessment: newHRV, enabledAt: later, now: later))
        XCTAssertNil(PressureNotice(assessment: newHRV, enabledAt: enabled, now: desk))
    }

    func testNoticeRechecksPulseAndSDNNExpirationsAtCreationAndDelivery() throws {
        let enabled = desk.addingTimeInterval(-3600)
        let early = assess(hrv: hrvHistory + [sample(35, -1020, duration: 60)])
        // Expire each signal independently while the other one is still fresh.
        for (assessment, seconds) in [(early, 180.0), (assess(), 900.0)] {
            let expiry = desk.addingTimeInterval(seconds)
            let before = expiry.addingTimeInterval(-1)
            let notice = try XCTUnwrap(PressureNotice(assessment: assessment, enabledAt: enabled, now: before))
            XCTAssertTrue(notice.isFresh(at: before))
            XCTAssertFalse(notice.isFresh(at: expiry))
            XCTAssertNil(PressureNotice(assessment: assessment, enabledAt: enabled, now: expiry))
            XCTAssertFalse(notice.allowsDelivery(lastHRV: nil, lastDelivery: nil, intervalMinutes: 15, now: expiry))
        }
        let notice = try XCTUnwrap(PressureNotice(assessment: assess(), enabledAt: enabled, now: desk))
        XCTAssertFalse(notice.isFresh(at: desk.addingTimeInterval(-1)))
    }

    func testNoticeRejectsDuplicateOrOlderSDNNAndRespectsDeliveryIntervals() throws {
        let notice = try XCTUnwrap(PressureNotice(assessment: assess(), enabledAt: low.date, now: desk))
        let old = desk.addingTimeInterval(-86400)
        func allowed(_ lastHRV: Date?, _ lastDelivery: Date?, _ minutes: Int) -> Bool {
            notice.allowsDelivery(lastHRV: lastHRV, lastDelivery: lastDelivery, intervalMinutes: minutes, now: desk)
        }
        XCTAssertTrue(allowed(nil, nil, 120))
        XCTAssertFalse(allowed(low.date, old, 15))
        XCTAssertFalse(allowed(low.date.addingTimeInterval(1), old, 15))
        XCTAssertFalse(allowed(old, desk.addingTimeInterval(1), 15))
        for setting in [15, 30, 60, 120, 240, 0, -1, 45, Int.max] {
            let minutes = [15, 30, 60, 120, 240].contains(setting) ? setting : 120
            let cutoff = desk.addingTimeInterval(-TimeInterval(minutes * 60))
            XCTAssertTrue(allowed(old, cutoff, setting))
            XCTAssertFalse(allowed(old, cutoff.addingTimeInterval(1), setting))
            XCTAssertTrue(allowed(cutoff, nil, setting))
            XCTAssertFalse(allowed(cutoff.addingTimeInterval(1), nil, setting))
            XCTAssertFalse(allowed(nil, cutoff.addingTimeInterval(1), setting))
        }
    }

    func testUnusuallyShortSleepOrInsufficientSleepHistoryPreventsPrompt() {
        let short = sleep(ending: nights[0].end, hours: 4)
        let result = assess(sleep: [short] + Array(nights.dropFirst()))
        XCTAssertTrue(result.hrvLow)
        XCTAssertTrue(result.pulse.repeatedHigh)
        XCTAssertTrue(result.sleep.isBelowUsual)
        reject(result, .poorSleep)
        reject(assess(sleep: []), .missingSleep)
        reject(assess(sleep: Array(nights.prefix(7))), .missingSleep)
        let manual = sleep(ending: nights[0].end, manual: true)
        reject(assess(sleep: [manual] + Array(nights.dropFirst())), .missingSleep)
        reject(assess(sleep: nights + [sleep(ending: desk.addingTimeInterval(-1200), hours: 0.5)]), .waking)
    }

    func testPulseRequiresFreshDataThreeWindowsAndHighLatestReading() {
        reject(assess(pulse: []), .waiting)
        reject(assess(after: 900), .waiting)
        XCTAssertTrue(assess(after: 899).shouldNotify)
        reject(assess(pulse: pulseHistory + [elevated[0], elevated[2]]), .collecting)
        reject(assess(pulse: Array(pulseHistory.dropLast()) + elevated), .collecting)
        reject(assess(pulse: pulseHistory + [elevated[0], elevated[1], sample(64, 0)]), .notRepeated)
    }

    func testWakeBufferMustEndBeforeTheObservationWindow() {
        let boundary = desk.addingTimeInterval(-48 * 60)
        let nap = sleep(ending: boundary, hours: 0.5)
        XCTAssertTrue(assess(sleep: nights + [nap]).shouldNotify)
        let later = sleep(ending: boundary.addingTimeInterval(1), hours: 0.5)
        reject(assess(sleep: nights + [later]), .waking)
    }

    func testSleepStartingAfterTheLastReadingStillPausesTheEstimate() {
        let nap = sleep(ending: desk.addingTimeInterval(120), hours: 1.0 / 60)
        XCTAssertTrue(assess(sleep: nights + [nap]).shouldNotify)
        reject(assess(sleep: nights + [nap], after: 120), .waking)
    }

    func testFreshSignalsAndComparableSleepSufficeForDisplayAndDelivery() throws {
        let now = desk.addingTimeInterval(600)
        let pair = assess(after: 600)
        XCTAssertEqual(LivePressure(assessment: pair, now: now).state, .elevated)
        let notice = try XCTUnwrap(PressureNotice(assessment: pair, enabledAt: low.date, now: now))
        XCTAssertTrue(notice.allowsDelivery(lastHRV: nil, lastDelivery: nil, intervalMinutes: 120, now: now))
    }

    func testSDNNMustBeMeasuredWithinTheWindowAndFresh() {
        reject(assess(hrv: []), .missingHRV)
        reject(assess(hrv: hrvHistory + [sample(35, -1021, duration: 60)]), .missingHRV)
        XCTAssertTrue(assess(hrv: hrvHistory + [sample(35, -1020, duration: 60)]).shouldNotify)
        let early = hrvHistory + [sample(35, -900, duration: 60)]
        reject(assess(hrv: early, after: 300), .missingHRV)
        XCTAssertTrue(assess(hrv: early, after: 299).shouldNotify)
        reject(assess(hrv: hrvHistory + [sample(35, 361, duration: 60)], after: 361), .missingHRV)
        XCTAssertTrue(assess(hrv: hrvHistory + [sample(35, 360, duration: 60)], after: 360).shouldNotify)
    }

    func testSDNNRejectsUnusableSamplesAndAReferenceFromAnotherSource() {
        for bad in [sample(35, -60, source: "Watch"), sample(35, -60, duration: 0),
                    sample(35, -60, duration: 60, manual: true), sample(35, -60, duration: 60, source: "Phone"),
                    sample(35, 1, duration: 60)] {
            reject(assess(hrv: hrvHistory + [bad]), .missingHRV)
        }
        let six = Array(hrvHistory.prefix(6))
        for seventh in [sample(55, -60, day: 7, duration: 60, source: "Phone"),
                        sample(55, -60, day: 7, duration: 73)] {
            reject(assess(hrv: six + [seventh, low]), .insufficientHRV)
        }
    }

    func testNoCherrypickingOfLowOrConflictingContemporaneousSDNN() {
        XCTAssertTrue(assess(hrv: hrvHistory + [low, low]).shouldNotify)
        reject(assess(hrv: hrvHistory + [low, sample(36, -60, duration: 60)]), .missingHRV)
        reject(assess(hrv: hrvHistory + [low, sample(35, -60, duration: 58)]), .missingHRV)
        reject(assess(hrv: hrvHistory + [low, sample(52, -120, duration: 60)]), .discordant)
        reject(assess(hrv: hrvHistory + [low, sample(52, -30, duration: 60)]), .discordant)
        let conflicting = [sample(31, -120, duration: 60), sample(32, -120, duration: 60)]
        reject(assess(hrv: hrvHistory + conflicting + [low]), .discordant)
        reject(assess(hrv: hrvHistory + [sample(32, -1021, duration: 60), low]), .discordant)
    }

    func testSDNNMustBeStrictlyBelowBothPersonalLimits() {
        reject(assess(hrv: hrvHistory + [sample(40, -60, duration: 60)]), .discordant)
        let broad = [20.0, 28, 32, 50, 52, 54, 56].enumerated().map {
            sample($0.element, -60, day: $0.offset + 1, duration: 60)
        }
        let equal = assess(hrv: broad + [sample(30, -60, duration: 60)])
        XCTAssertEqual(equal.reference?.lower, 30)
        reject(equal, .discordant)
        XCTAssertTrue(assess(hrv: broad + [sample(29, -60, duration: 60)]).shouldNotify)
    }

    func testHistoricalSleepCannotSupplyTheSeventhComparableDay() {
        let past = pulseHistory[6].date
        let nap = sleep(ending: past.addingTimeInterval(600), hours: 0.5)
        let result = assess(sleep: nights + [nap])
        XCTAssertEqual(result.pulse.comparisonDays, 6)
        XCTAssertNil(result.reference)
        reject(result, .collecting)

        // The post-wake buffer overlaps the first half of SDNN but ends before its timestamp and pulse.
        let earlier = sleep(ending: past.addingTimeInterval(-30 * 60 - 90), hours: 0.5)
        let partial = assess(sleep: nights + [earlier])
        XCTAssertEqual(partial.pulse.comparisonDays, 7)
        reject(partial, .insufficientHRV)
    }

    func testMidnightCannotTurnAnInWindowSDNNIntoASeventhHistoricalNight() {
        let midnight = calendar.startOfDay(for: desk).addingTimeInterval(8 * 60)
        let shift = midnight.timeIntervalSince(desk)
        func moved(_ sample: TimedValue) -> TimedValue {
            TimedValue(date: sample.date.addingTimeInterval(shift), value: sample.value,
                       source: sample.source, duration: sample.duration)
        }
        let shiftedNights = nights.map { sleep(ending: $0.end.addingTimeInterval(shift)) }
        let recent = [sample(35, -660, duration: 60), low]
        func atMidnight(_ history: [TimedValue]) -> PressureAssessment {
            PressureAssessment(sedentary: (pulseHistory + elevated).map(moved),
                               hrv: (history + recent).map(moved), nights: shiftedNights,
                               now: midnight, calendar: calendar)
        }
        reject(atMidnight(Array(hrvHistory.dropFirst())), .insufficientHRV)
        XCTAssertTrue(atMidnight(hrvHistory).shouldNotify)
    }
}
