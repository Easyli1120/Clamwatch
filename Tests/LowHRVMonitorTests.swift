import Foundation
import XCTest
@testable import CalmCore

final class LowHRVMonitorTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
    private let start = Date(timeIntervalSince1970: 1_770_120_000) // 12:00 UTC

    private var history: [TimedValue] {
        (1...7).map { TimedValue(date: start.addingTimeInterval(-Double($0) * 86_400), value: 50) }
    }

    private func point(_ minutes: Int, _ value: Double) -> TimedValue {
        TimedValue(date: start.addingTimeInterval(Double(minutes) * 60), value: value)
    }

    func testAnEpisodeNotifiesOnceUntilAClearReadingRearmsIt() throws {
        var monitor = LowHRVMonitor(enabledAt: start)
        let first = point(1, 30), second = point(5, 35), clear = point(8, 40), third = point(10, 31)
        let notice = try XCTUnwrap(monitor.consume(history + [second, first], now: second.date, calendar: calendar))
        XCTAssertEqual(notice.episodeID, first.date)
        XCTAssertEqual(notice.sample, second)
        XCTAssertEqual(notice.baseline, 50)
        monitor.markDelivered(episodeID: notice.episodeID)
        let continued = point(7, 32)
        XCTAssertNil(monitor.consume(history + [continued], now: continued.date, calendar: calendar))
        // Exactly 80% of the reference is classified as usual. The next low opens a new episode.
        let next = try XCTUnwrap(monitor.consume(history + [third, clear], now: third.date, calendar: calendar))
        XCTAssertEqual(next.episodeID, third.date)
        monitor.markDelivered(episodeID: notice.episodeID)
        XCTAssertEqual(monitor.episode?.delivered, false)
    }

    func testAlreadyRecoveredBatchAndLateBackfillDoNotNotify() {
        var monitor = LowHRVMonitor(enabledAt: start)
        let low = point(2, 25), clear = point(8, 55)
        XCTAssertNil(monitor.consume(history + [clear, low, low], now: clear.date, calendar: calendar))
        XCTAssertNil(monitor.episode)
        XCTAssertEqual(monitor.cursor, clear.date)
        XCTAssertNil(monitor.consume(history + [point(6, 20)], now: point(10, 50).date, calendar: calendar))
        XCTAssertEqual(monitor.cursor, clear.date)
    }

    func testRetryRequiresVisibleFreshLowAndSurvivesRestart() throws {
        var monitor = LowHRVMonitor(enabledAt: start)
        let low = point(3, 30)
        let snapshot = history + [low, low]
        let notice = try XCTUnwrap(monitor.consume(snapshot, now: low.date, calendar: calendar))
        // A failed send makes no acknowledgement. Restart from precisely the stored cursor.
        var restored = try JSONDecoder().decode(LowHRVMonitor.self, from: JSONEncoder().encode(monitor))
        XCTAssertEqual(restored, monitor)
        XCTAssertNil(restored.consume(history, now: point(4, 50).date, calendar: calendar))
        XCTAssertEqual(restored.consume(snapshot, now: point(5, 50).date, calendar: calendar), notice)
        restored.markDelivered(episodeID: notice.episodeID)
        restored = try JSONDecoder().decode(LowHRVMonitor.self, from: JSONEncoder().encode(restored))
        XCTAssertNil(restored.consume(snapshot, now: point(6, 50).date, calendar: calendar))
    }

    func testNoAlertsBeforeEnableInFutureOrFromExpiredReading() {
        var monitor = LowHRVMonitor(enabledAt: start)
        let old = point(-1, 20), atEnable = point(0, 20), future = point(10, 20)
        XCTAssertNil(monitor.consume(history + [old, atEnable, future], now: start, calendar: calendar))
        XCTAssertNil(monitor.episode)
        let low = point(5, 30)
        let snapshot = history + [low]
        XCTAssertNil(monitor.consume(snapshot, now: low.date.addingTimeInterval(7_201), calendar: calendar))
        XCTAssertEqual(monitor.episode?.id, low.date)
        XCTAssertEqual(monitor.episode?.delivered, false)

        var onBoundary = LowHRVMonitor(enabledAt: start)
        XCTAssertNotNil(onBoundary.consume(snapshot, now: low.date.addingTimeInterval(7_200), calendar: calendar))
    }

    func testUnknownBaselineAndConflictingTimestampCannotAssertRecovery() throws {
        var monitor = LowHRVMonitor(enabledAt: start)
        let low = point(1, 30), uncertain = point(2, 60)
        let original = try XCTUnwrap(monitor.consume(history + [low], now: low.date, calendar: calendar))
        XCTAssertNil(monitor.consume(Array(history.dropLast()) + [uncertain], now: uncertain.date, calendar: calendar))
        XCTAssertEqual(monitor.episode?.id, original.episodeID)
        let normalAtConflict = point(3, 80), lowAtConflict = point(3, 25)
        XCTAssertNil(monitor.consume(history + [normalAtConflict, lowAtConflict],
                                     now: normalAtConflict.date, calendar: calendar))
        XCTAssertEqual(monitor.cursor, normalAtConflict.date)
        XCTAssertEqual(monitor.episode?.id, original.episodeID)

        let stillLow = point(4, 29)
        let retry = try XCTUnwrap(monitor.consume(history + [stillLow], now: stillLow.date, calendar: calendar))
        XCTAssertEqual(retry.episodeID, original.episodeID)
        XCTAssertEqual(retry.sample, stillLow)
    }
}
