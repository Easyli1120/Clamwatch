import Foundation
import XCTest
@testable import CalmCore

final class SleepScoreTests: XCTestCase {
    private let hour: Double = 3600
    private let anchor = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ segments: [(SleepRecordStage, TimeInterval)], manual: Bool = false,
                         settlingTime: TimeInterval = 3600) throws -> MainSleepSession {
        var time = anchor
        let records = segments.map { stage, seconds in
            let end = time.addingTimeInterval(seconds)
            defer { time = end }
            return SleepRecord(interval: DateInterval(start: time, end: end), stage: stage,
                               sourceID: "phone", sourceName: "健康", isManual: manual)
        }
        return try XCTUnwrap(MainSleepSessions.sleepRecords(
            records, observed: DateInterval(start: anchor.addingTimeInterval(-7200), end: time.addingTimeInterval(settlingTime))
        ).first)
    }

    func testOneNightAtPublishedAnchorsEarnsSixIndependentHundreds() throws {
        let window = 8 * hour
        let score = SleepScore.evaluate(try session([(.core, window * 0.58), (.rem, window * 0.25), (.deep, window * 0.17)]))
        XCTAssertEqual(score.duration?.value, window)
        XCTAssertEqual(score.longInterruptions?.value, 0)
        XCTAssertEqual(score.continuity?.value, 5)
        XCTAssertEqual(score.actualSleep?.value, 1)
        XCTAssertEqual(try XCTUnwrap(score.rem?.value), 0.25, accuracy: 0.000001)
        XCTAssertEqual(try XCTUnwrap(score.deep?.value), 0.17, accuracy: 0.000001)
        XCTAssertEqual(score.availableCount, 6)
        XCTAssertEqual(score.total, 100)
    }

    func testMeanIsEquallyWeightedAndAllPercentagesUseTheWholeWindow() throws {
        let window = 8 * hour
        let score = SleepScore.evaluate(try session([(.core, 3.2 * hour), (.awake, 0.8 * hour),
                                                    (.rem, 2 * hour), (.deep, 2 * hour)]))
        XCTAssertEqual(score.duration?.value, window)
        XCTAssertEqual(score.duration?.points, 100)
        XCTAssertEqual(score.longInterruptions?.points, 20)
        XCTAssertEqual(score.continuity?.points, 71)
        XCTAssertEqual(score.actualSleep?.points, 90)
        XCTAssertEqual(score.rem?.points, 100)
        XCTAssertEqual(score.deep?.points, 53)
        XCTAssertEqual(score.total, 72)
    }

    func testOneMinuteThresholdUsesFullJoinedWakeBoutWithoutCountingEdges() throws {
        let night = try session([(.awake, 300), (.core, 2 * hour), (.awake, 30), (.awake, 30),
                                 (.deep, hour), (.awake, 20), (.awake, 41), (.rem, hour), (.awake, 900)])
        XCTAssertEqual(night.stageDurations[.awake], 1321)
        XCTAssertEqual(night.awakeDuration, 121)
        XCTAssertEqual(SleepScore.evaluate(night).longInterruptions?.value, 61)
    }

    func testFrequentShortBreaksLowerContinuityAtTheSameConfirmedWakeAndLongWakeTime() throws {
        let a = try session([(.core, 4 * hour), (.awake, 120), (.rem, 4 * hour)])
        let b = try session([(.core, 2 * hour), (.awake, 61), (.deep, 2 * hour),
                             (.awake, 61), (.rem, 2 * hour), (.awake, 62), (.core, 2 * hour)])
        let c = try session([(.core, 4 * hour), (.awake, 184), (.rem, 4 * hour)])
        XCTAssertEqual(SleepScore.evaluate(b).actualSleep?.value, SleepScore.evaluate(c).actualSleep?.value)
        XCTAssertEqual(SleepScore.evaluate(b).longInterruptions?.value, 184)
        XCTAssertEqual(SleepScore.evaluate(b).longInterruptions?.points, SleepScore.evaluate(c).longInterruptions?.points)
        XCTAssertEqual(SleepScore.evaluate(a).continuity?.points, 71)
        XCTAssertEqual(SleepScore.evaluate(b).continuity?.points, 50)
        XCTAssertEqual(SleepScore.evaluate(c).continuity?.points, 71)
    }

    func testBothHighAndLowStageProportionsReduceTheirScores() throws {
        let window = 8 * hour
        for (rem, deep) in [(0.15, 0.10), (0.35, 0.24)] {
            let score = SleepScore.evaluate(try session([(.rem, window * rem), (.deep, window * deep),
                                                         (.core, window * (1 - rem - deep))]))
            XCTAssertEqual(score.rem?.points, 60)
            XCTAssertEqual(score.deep?.points, 59)
        }
    }

    func testDurationChoiceAndManualRecordProvideOnlyTheAvailableComponent() throws {
        let night = try session([(.unspecified, 6 * hour)], manual: true)
        let score = SleepScore.evaluate(night)
        XCTAssertEqual(score.duration?.points, 75)
        XCTAssertEqual(score.availableCount, 1)
        XCTAssertNil(score.total)
        XCTAssertNil(score.actualSleep)
        XCTAssertNil(score.rem)
        XCTAssertEqual(score.unavailableReason, .insufficientStages)
        XCTAssertEqual(SleepScore.evaluate(night, targetHours: 9).duration?.points, 67)
    }

    func testMissingStagesDoNotReduceAvailableIndependentMeasurementsToZero() throws {
        let night = try session([(.unspecified, 3 * hour), (.awake, 600), (.unspecified, 3 * hour)])
        let score = SleepScore.evaluate(night)
        XCTAssertEqual(score.availableCount, 4)
        XCTAssertEqual(score.longInterruptions?.value, 600)
        XCTAssertEqual(score.continuity?.points, 71)
        XCTAssertNil(score.total)
        XCTAssertNil(score.rem)
        XCTAssertNil(score.deep)
        let flat = try session([(.core, 8 * hour)])
        XCTAssertEqual(SleepScore.evaluate(flat).availableCount, 1)
    }

    func testIncompleteAndShortNightsCannotHaveAnOverallScore() throws {
        let brief = try session([(.core, hour), (.deep, 1200)])
        XCTAssertEqual(SleepScore.evaluate(brief).unavailableReason, .shortSleep)
        let recent = try session([(.core, 5 * hour), (.deep, 2 * hour)], settlingTime: 60)
        XCTAssertEqual(SleepScore.evaluate(recent).unavailableReason, .incomplete)
        XCTAssertEqual(SleepScore.evaluate(recent).availableCount, 0)
    }

    func testLegacyCacheWithWakingTimeCannotInventTheMissingPattern() throws {
        let recent = try session([(.core, 3 * hour), (.awake, 600), (.deep, hour), (.rem, 2 * hour)])
        let encoded = try JSONEncoder().encode(recent)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json.removeValue(forKey: "longInterruptionDuration")
        json.removeValue(forKey: "sleepBoutConcentration")
        let restored = try JSONDecoder().decode(MainSleepSession.self, from: JSONSerialization.data(withJSONObject: json))
        let score = SleepScore.evaluate(restored)
        XCTAssertEqual(score.availableCount, 4)
        XCTAssertEqual(score.unavailableReason, .missingBoutData)
        XCTAssertNil(score.longInterruptions)
        XCTAssertNil(score.continuity)
        XCTAssertNil(score.total)
    }

    func testLegacyContinuousNightCanRecoverItsTimingFromConfirmedZeroWake() throws {
        var night = try session([(.core, 4 * hour), (.rem, 2 * hour), (.deep, 2 * hour)])
        night.longInterruptionDuration = nil
        night.sleepBoutConcentration = nil
        let score = SleepScore.evaluate(night)
        XCTAssertEqual(score.longInterruptions?.value, 0)
        XCTAssertEqual(score.continuity?.value, 5)
        XCTAssertNotNil(score.total)
    }

    func testSubMillisecondEdgesDoNotSplitWakeOrInventStageConflict() throws {
        func row(_ from: Double, _ to: Double, _ stage: SleepRecordStage) -> SleepRecord {
            SleepRecord(interval: DateInterval(start: anchor.addingTimeInterval(from), end: anchor.addingTimeInterval(to)),
                        stage: stage, sourceID: "watch", sourceName: "watch", isManual: false)
        }
        let tiny = 0.000_000_24
        let rows = [row(0, 8000 + tiny, .core), row(8000, 12_000, .rem),
                    row(12_000, 12_030, .awake), row(12_030 + tiny, 12_061, .awake),
                    row(12_061, 20_000, .deep)]
        let observed = DateInterval(start: anchor.addingTimeInterval(-7200), end: anchor.addingTimeInterval(25_000))
        let result = try XCTUnwrap(MainSleepSessions.sleepRecords(rows, observed: observed).first)
        XCTAssertEqual(result.ambiguousStageDuration, 0)
        XCTAssertEqual(result.unobservedDuration, 0)
        XCTAssertEqual(try XCTUnwrap(result.longInterruptionDuration), 61, accuracy: 0.001)
        XCTAssertNotNil(SleepScore.evaluate(result).total)
    }
}
