import Foundation
import XCTest
@testable import CalmCore

final class SleepSyncStateTests: XCTestCase {
    private let first = Date(timeIntervalSince1970: 1_790_000_000)

    func testFreshContextBeatsLateErrorOrMalformedResponse() throws {
        var state = SleepSyncState()
        let token = try XCTUnwrap(state.begin())
        XCTAssertNil(state.begin())
        XCTAssertTrue(state.accept(first))
        XCTAssertNil(state.pending)
        XCTAssertFalse(state.finish(token))
        XCTAssertFalse(state.accept(first.addingTimeInterval(1), replyTo: token))
    }

    func testRepeatedDrinkContextDoesNotFinishRefresh() throws {
        var state = SleepSyncState()
        XCTAssertTrue(state.accept(first))
        let token = try XCTUnwrap(state.begin())
        XCTAssertFalse(state.accept(first))
        XCTAssertFalse(state.accept(first.addingTimeInterval(-1)))
        XCTAssertEqual(state.pending, token)
        XCTAssertTrue(state.accept(first.addingTimeInterval(1), replyTo: token))
        XCTAssertNil(state.pending)
        XCTAssertFalse(state.finish(token))
    }

    func testTimeoutAllowsRetryWithoutStaleReplyTakingOver() throws {
        var state = SleepSyncState()
        let old = try XCTUnwrap(state.begin())
        XCTAssertTrue(state.finish(old))
        let retry = try XCTUnwrap(state.begin())
        XCTAssertFalse(state.finish(old))
        XCTAssertFalse(state.accept(first, replyTo: old))
        XCTAssertEqual(state.pending, retry)
        XCTAssertTrue(state.accept(first.addingTimeInterval(1)))
        XCTAssertFalse(state.finish(retry))
    }
}
