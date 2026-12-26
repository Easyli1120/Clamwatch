import XCTest
@testable import CalmCore

final class PressureCadenceTests: XCTestCase {
    func testExactlySixMinutesWithoutIntermediateCheck() {
        var schedule = PressureCadence()
        XCTAssertEqual(PressureCadence.interval, 360)
        for cycle in 0..<10 {
            let start = Double(cycle * 360)
            XCTAssertFalse(schedule.advance(elapsed: start + 179.99))
            XCTAssertFalse(schedule.advance(elapsed: start + 180))
            XCTAssertFalse(schedule.advance(elapsed: start + 359.99))
            XCTAssertTrue(schedule.advance(elapsed: start + 360))
            XCTAssertFalse(schedule.advance(elapsed: start + 360))
        }
    }

    func testMissedTicksCoalesceAndKeepTheOriginalPhase() {
        var schedule = PressureCadence()
        XCTAssertTrue(schedule.advance(elapsed: 551))
        XCTAssertEqual(schedule.next, 720)
        XCTAssertTrue(schedule.advance(elapsed: 726))
        XCTAssertFalse(schedule.advance(elapsed: 903))
        XCTAssertEqual(schedule.next, 1080)
        XCTAssertTrue(schedule.advance(elapsed: 8012))
        XCTAssertFalse(schedule.advance(elapsed: 8013))
        XCTAssertEqual(schedule.next, 8280)
    }
}
