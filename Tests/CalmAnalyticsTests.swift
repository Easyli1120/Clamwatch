import Foundation
import XCTest
@testable import CalmCore

final class CalmAnalyticsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func date(_ offset: Int, hour: Int = 12) -> Date {
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: hour))!
        return calendar.date(byAdding: .day, value: offset, to: day)!
    }

    private func sample(_ offset: Int, _ value: Double, hour: Int = 12) -> TimedValue {
        TimedValue(date: date(offset, hour: hour), value: value)
    }

    func testReferenceUsesSevenDistinctPriorDaysAtMostThirtyDaysBack() throws {
        var samples = [-31, -30, -25, -8, -6, -2, -1].map { sample($0, 50) }
        samples += [sample(0, 35), sample(0, 45, hour: 6)]
        let warming = SignalAnalysis(samples: samples, kind: .hrv, now: date(0), calendar: calendar)
        let early = try XCTUnwrap(warming.latest)
        XCTAssertEqual(early.baselineDays, 6)
        XCTAssertNil(early.baseline)
        XCTAssertNil(early.band)
        XCTAssertFalse(early.isElevatedLoad)

        samples.append(sample(-3, 50))
        // Heavy sampling on one day must not dominate the baseline.
        samples += (0..<20).map { sample(-1, 150, hour: $0) }
        let established = SignalAnalysis(samples: samples, kind: .hrv, now: date(0), calendar: calendar)
        let reading = try XCTUnwrap(established.latest)
        XCTAssertEqual(reading.baselineDays, 7)
        XCTAssertEqual(reading.baseline, 50)
        XCTAssertEqual(reading.band, .belowUsual)
        XCTAssertTrue(reading.isElevatedLoad)
    }

    func testHistoricalReadingComparedOnlyWithItsOwnPast() throws {
        var samples = (-17 ... -11).map { sample($0, 60) }
        samples += [sample(-10, 75), sample(-10, 65, hour: 7)]
        samples += (-9 ... -2).map { sample($0, 100) }
        samples += [sample(1, 200), sample(0, .nan), sample(0, .infinity), sample(0, 0)]
        let analysis = SignalAnalysis(samples: samples.reversed(), kind: .quietHeartRate,
                                      now: date(0), calendar: calendar)
        XCTAssertEqual(analysis.latest?.sample.date, date(-2))
        let history = analysis.readings(on: date(-10))
        XCTAssertEqual(history.map(\.sample.value), [75, 65])
        let first = try XCTUnwrap(history.first)
        XCTAssertEqual(first.baseline, 60)
        XCTAssertEqual(first.band, .aboveUsual)
        XCTAssertTrue(first.isElevatedLoad)
        XCTAssertEqual(history.last?.band, .usual)
        XCTAssertTrue(analysis.readings(on: date(0)).isEmpty)
    }

    func testReportsPreserveMissingDaysAndCompareAdjacentPeriods() {
        let samples = [sample(-7, 40), sample(-7, 60, hour: 6), sample(-6, 70), sample(0, 80)]
        let analysis = SignalAnalysis(samples: samples, kind: .restingHeartRate, now: date(0), calendar: calendar)
        let days = analysis.days(7)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.median, 70)
        XCTAssertEqual(days.last?.median, 80)
        XCTAssertNil(days[1].median)
        XCTAssertEqual(days[1].count, 0)
        let report = analysis.report(days: 7)
        XCTAssertEqual(report.median, 75)
        XCTAssertEqual(report.previousMedian, 50)
        XCTAssertEqual(report.delta, 25)
        XCTAssertEqual(report.sampleCount, 2)
        XCTAssertEqual(report.observedDays, 2)
        XCTAssertEqual(report.previousObservedDays, 1)
        XCTAssertNil(analysis.report(days: 30).delta)
    }

    func testDaysFollowLocalMidnightsAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 1)))
        let analysis = SignalAnalysis(samples: [], kind: .hrv, now: now, calendar: calendar)
        let days = analysis.days(3)
        XCTAssertEqual(days.map { calendar.component(.hour, from: $0.date) }, [0, 0, 0])
        XCTAssertEqual(days.map { calendar.component(.day, from: $0.date) }, [7, 8, 9])
        XCTAssertNil(analysis.latest)
        XCTAssertNil(analysis.report(days: 7).median)
    }

    func testSleepClipsOverlappingSourcesAtBothEndsAndPreservesGaps() {
        let window = DateInterval(start: date(-1, hour: 18), end: date(0, hour: 12))
        let asleep = [
            DateInterval(start: date(-1, hour: 17), end: date(-1, hour: 21)),
            DateInterval(start: date(-1, hour: 20), end: date(0, hour: 2)),
            DateInterval(start: date(-1, hour: 21), end: date(0, hour: 1)),
            DateInterval(start: date(0, hour: 3), end: date(0, hour: 6)),
            DateInterval(start: date(0, hour: 11), end: date(0, hour: 13))
        ]
        XCTAssertEqual(SleepSummary.duration(in: window, asleep: asleep.reversed()), 12 * 3600)
        XCTAssertNil(SleepSummary.duration(in: window, asleep: [
            DateInterval(start: window.end, duration: 10)
        ]))
    }
}
