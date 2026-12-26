import Foundation
import XCTest
@testable import CalmCore

final class PulseEstimateTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }
    private let now = Date(timeIntervalSince1970: 1_728_000_000 + 12 * 3600)

    private func sample(_ value: Double, days: Int = 0, seconds: Int = 0,
                        source: String = "Watch", manual: Bool = false) -> TimedValue {
        TimedValue(date: now.addingTimeInterval(Double(seconds - days * 86400)), value: value,
                   source: source, isManual: manual)
    }

    private func history(_ values: [Double]) -> [TimedValue] {
        values.enumerated().map { sample($0.element, days: $0.offset + 1) }
    }

    private func threeWindows(_ bpm: Double) -> [TimedValue] {
        [-720, -360, 0].map { sample(bpm, seconds: $0) }
    }

    private func estimate(_ samples: [TimedValue], at date: Date? = nil) -> PulseEstimate {
        PulseEstimate(sedentary: samples, now: date ?? now, calendar: calendar)
    }

    func testCannotReuseMissingFutureOrStaleData() {
        XCTAssertEqual(estimate([sample(.infinity), sample(-12), sample(60, seconds: 1)]).state, .noSamples)
        let days = (1...7).map { sample(60, days: $0) }
        let old = estimate(days + [sample(70, seconds: -900)])
        XCTAssertEqual(old.state, .stale)
        XCTAssertNil(old.recentBPM)
        XCTAssertNotNil(old.measuredAt)
        XCTAssertEqual(estimate(days + [sample(70, seconds: -899)]).state, .available(100))
    }

    func testPreviousThirtyDaysAndSimilarHoursOnly() {
        var history = (1...6).map { sample(55, days: $0) }
        history += [sample(90, days: 31), sample(95, days: 7, seconds: 7260), sample(55, seconds: -3600)]
        let result = estimate(history + [sample(56)])
        XCTAssertEqual(result.state, .building)
        XCTAssertEqual(result.comparisonDays, 6)
        XCTAssertNil(result.referenceBPM)
        history.append(sample(55, days: 30, seconds: -7200))
        XCTAssertEqual(estimate(history + [sample(56)]).state, .available(100))
    }

    func testRecentSixMinuteMedianAndDayWeighting() {
        let history = (1...6).map { sample(60, days: $0) }
            + (0...14).map { sample(80, days: 7, seconds: $0 * 360) }
        let values = history + [sample(79), sample(60, seconds: -180), sample(40, seconds: -359),
                                sample(85, seconds: -360)]
        let result = estimate(values.reversed())
        XCTAssertEqual(result.sampleCount, 3)
        XCTAssertEqual(result.recentBPM, 60)
        XCTAssertEqual(result.referenceBPM, 60)
        XCTAssertEqual(result.state, .available(43))
        XCTAssertEqual(result, estimate(values))
    }

    func testOvernightWindowAvoidsDoubleCounting() {
        let midnight = now.addingTimeInterval(-12 * 3600)
        let evening = (1...7).map { sample(60, days: $0, seconds: -13 * 3600) }
        let samples = evening + [sample(60, seconds: -12 * 3600), sample(60, seconds: -12 * 3600 - 60)]
        let result = estimate(samples, at: midnight)
        XCTAssertEqual(result.state, .available(50))
        XCTAssertEqual(result.sampleCount, 2)
        XCTAssertEqual(result.comparisonDays, 7)
    }

    func testPreviousTwoWindowsCannotSupplyASeventhDayAcrossMidnight() {
        let offset = -12 * 3600 + 120
        let days = (2...7).map { sample(60, days: $0, seconds: offset) }
        let recent = [-720, -360, 0].map { sample(92, seconds: offset + $0) }
        let result = estimate(days + recent, at: now.addingTimeInterval(Double(offset)))
        XCTAssertEqual(result.state, .building)
        XCTAssertEqual(result.comparisonDays, 6)
        XCTAssertNil(result.referenceBPM)
        XCTAssertFalse(result.repeatedHigh)
    }

    func testDenseSamplesUseOneMedianPerSixMinuteBlock() {
        let history = (1...7).flatMap { day in
            [sample(50, days: day), sample(58, days: day, seconds: 100),
             sample(90, days: day, seconds: 150), sample(70, days: day, seconds: 360)]
        }
        let result = estimate(history + [sample(60)])
        XCTAssertEqual(result.referenceBPM, 64)
        XCTAssertEqual(result.state, .available(50))
    }

    func testQuartilesAndRankUseTheSameDayWeightedDistribution() {
        let split = (1...4).flatMap { day in
            [sample(50, days: day), sample(80, days: day, seconds: 360)]
        }
        let single = (5...7).map { sample(60, days: $0) }
        // Four split days contribute two days' weight at each extreme.
        let result = estimate(split + single + [sample(60)])
        XCTAssertEqual(result.lowerBPM, 50)
        XCTAssertEqual(result.referenceBPM, 60)
        XCTAssertEqual(result.upperBPM, 80)
        XCTAssertEqual(result.state, .available(50))
    }

    func testRepeatedHighRequiresAllThreeNonoverlappingWindows() {
        let days = history([50, 54, 58, 60, 64, 66, 70, 74])
        XCTAssertFalse(estimate(days + [sample(103)]).repeatedHigh)
        XCTAssertFalse(estimate(days + [sample(90, seconds: -370), sample(92)]).repeatedHigh)
        XCTAssertFalse(estimate(days + [-720, -359, 0].map { sample(90, seconds: $0) }).repeatedHigh)
        XCTAssertFalse(estimate(days + [-1080, -360, 0].map { sample(90, seconds: $0) }).repeatedHigh)
        XCTAssertTrue(estimate(days + [-1079, -719, 0].map { sample(90, seconds: $0) }).repeatedHigh)
        XCTAssertTrue(estimate(days + threeWindows(90)).repeatedHigh)
    }

    func testFencesAreStrictAndFlatHistoryCannotTriggerRepeatedHigh() {
        let wide = history([50, 54, 58, 60, 64, 66, 70, 74])
        let atFence = estimate(wide + threeWindows(86))
        XCTAssertEqual(atFence.lowerBPM, 56)
        XCTAssertEqual(atFence.referenceBPM, 62)
        XCTAssertEqual(atFence.upperBPM, 68)
        XCTAssertFalse(atFence.repeatedHigh) // 68 + 1.5 × (68 − 56)
        XCTAssertTrue(estimate(wide + threeWindows(87)).repeatedHigh)

        let narrow = history([58, 59, 60, 60, 60, 60, 61, 62])
        XCTAssertFalse(estimate(narrow + threeWindows(66)).repeatedHigh) // 60 × 1.1
        XCTAssertTrue(estimate(narrow + threeWindows(67)).repeatedHigh)
        let flat = history(Array(repeating: 60, count: 7))
        XCTAssertFalse(estimate(flat + threeWindows(105)).repeatedHigh)
    }

    func testEveryWindowMedianAndLatestReadingMustBeHigh() {
        let days = history([50, 54, 58, 60, 64, 66, 70, 74])
        for end in [-720, -360, 0] {
            let normal = [sample(60, seconds: end - 10), sample(62, seconds: end - 20)]
            XCTAssertFalse(estimate(days + threeWindows(95) + normal).repeatedHigh)
        }
        let recovered = [-720, -360, -120, -60].map { sample(95, seconds: $0) } + [sample(60)]
        let result = estimate(days + recovered)
        XCTAssertEqual(result.recentBPM, 95)
        XCTAssertFalse(result.repeatedHigh)
    }

    func testManualOtherSourceAndConflictingReadingsCannotSupplyReferenceDays() {
        let days = history([50, 54, 58, 60, 64, 66])
        let invalid = [sample(80, days: 7, manual: true), sample(80, days: 8, source: "Other"),
                       sample(80, days: 9), sample(81, days: 9)]
        let result = estimate(days + invalid + threeWindows(95))
        XCTAssertEqual(result.comparisonDays, 6)
        XCTAssertEqual(result.state, .building)
        XCTAssertFalse(result.repeatedHigh)
    }

    func testRecentDuplicatesConflictsAndManualInputCannotInflateTheMedian() {
        let days = history([50, 54, 58, 60, 64, 66, 70, 74])
        let high = sample(100, seconds: -105)
        let recent = [high, high, high, sample(55, seconds: -90), sample(62, seconds: -60),
                      sample(99, seconds: -30), sample(103, seconds: -30), sample(122, manual: true)]
        let result = estimate(days + recent)
        XCTAssertEqual(result.measuredAt, sample(62, seconds: -60).date)
        XCTAssertEqual(result.sampleCount, 3)
        XCTAssertEqual(result.recentBPM, 62)
        XCTAssertEqual(result, estimate(days + Array(recent.reversed())))
    }

    func testOtherSourceCannotFillMissingMiddleWindow() {
        let days = history([50, 54, 58, 60, 64, 66, 70, 74])
        let recent = [sample(95, seconds: -720), sample(95, seconds: -360, source: "Other"), sample(95)]
        XCTAssertFalse(estimate(days + recent).repeatedHigh)
    }

    func testSDNNRangeUsesComparableDaysAndIgnoresInvalidSources() throws {
        func value(_ day: Int, _ milliseconds: Double, _ offset: Int = 0) -> TimedValue {
            let date = sample(milliseconds, days: day, seconds: offset).date
            return TimedValue(date: date, value: milliseconds, source: "Watch", duration: 60)
        }
        let current = value(0, 68)
        var samples = (1...7).map { value($0, Double($0 * 10)) }
        var manual = value(8, 120)
        manual.isManual = true
        var other = value(9, 120)
        other.source = "Other"
        var long = value(10, 120)
        long.duration = 300
        samples += [manual, other, long, value(11, 120, 8000), value(0, 125, -10), value(31, 105),
                    value(12, 105), value(12, 108), value(1, 10), current]
        let range = try XCTUnwrap(SignalAnalysis(samples: samples, kind: .hrv, now: now, calendar: calendar).hrvReference)
        XCTAssertEqual(range.dayCount, 7)
        XCTAssertEqual([range.lower, range.center, range.upper], [25, 40, 55])
        XCTAssertNil(SignalAnalysis(samples: samples, kind: .quietHeartRate, now: now, calendar: calendar).hrvReference)
        XCTAssertNil(HRVReference(reading: manual, samples: samples, calendar: calendar))
        XCTAssertNil(HRVReference(reading: current, samples: Array(samples.prefix(6)), calendar: calendar))
    }

    func testPreferMatchingWeekdayGroupOnlyWhenEnoughDaysExist() {
        let weekend = calendar.isDateInWeekend(now)
        let samples = (1...30).map { day -> TimedValue in
            let isWeekend = calendar.isDateInWeekend(sample(60, days: day).date)
            return sample(isWeekend == weekend ? 74 : 58, days: day)
        }
        let matched = estimate(samples + [sample(75)])
        XCTAssertEqual(matched.weekendReference, weekend)
        XCTAssertTrue(matched.nearBaseline)
        XCTAssertEqual(matched.label, "接近平时")
        XCTAssertEqual(matched.referenceBPM, 74)
        let fallback = estimate(Array(samples.prefix(7)) + [sample(75)])
        XCTAssertNil(fallback.weekendReference)
        XCTAssertEqual(fallback.comparisonDays, 7)
    }
}
