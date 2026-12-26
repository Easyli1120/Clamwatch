import Foundation
import XCTest
@testable import CalmCore

final class PressureFreshnessTests: XCTestCase {
    private let sampleTime = Date(timeIntervalSinceReferenceDate: 800_000_000.25)

    func testSDNNAgeUsesTheFullTimestampAndRejectsFutureReadings() {
        func fresh(after seconds: TimeInterval) -> Bool {
            PressureAssessment.isFreshHRV(sampleTime, at: sampleTime.addingTimeInterval(seconds))
        }
        XCTAssertFalse(fresh(after: -0.25))
        XCTAssertTrue(fresh(after: 0))
        XCTAssertTrue(fresh(after: 1200 - 0.25))
        XCTAssertFalse(fresh(after: 1200))
    }

    func testSinglePulseAgesOutEvenBeforeABaselineIsAvailable() {
        let pulse = TimedValue(date: sampleTime, value: 73, source: "Watch")
        let snapshot = PressureAssessment(sedentary: [pulse], hrv: [], nights: [], now: sampleTime)
        func display(after seconds: TimeInterval) -> LivePressure.State {
            LivePressure(assessment: snapshot, now: sampleTime.addingTimeInterval(seconds)).state
        }
        XCTAssertEqual(display(after: -0.25), .noReading)
        XCTAssertEqual(display(after: 0), .learning)
        XCTAssertEqual(display(after: 900 - 0.25), .learning)
        XCTAssertEqual(display(after: 900), .stale)
        XCTAssertFalse(snapshot.shouldNotify)
    }
}
