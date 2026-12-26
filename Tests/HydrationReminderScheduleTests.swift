import XCTest
@testable import CalmCore

final class HydrationReminderScheduleTests: XCTestCase {
    func testDefaultIsOffAndDailySlotsIncludeAlignedEnd() {
        var plan = HydrationReminderSchedule()
        XCTAssertFalse(plan.enabled)
        XCTAssertTrue(plan.changes(pending: []).add.isEmpty)
        plan.enabled = true
        XCTAssertEqual(plan.dailyMinutes, [540, 660, 780, 900, 1020, 1140])
        plan.endMinute = 1130
        XCTAssertEqual(plan.dailyMinutes, [540, 660, 780, 900, 1020])
        plan.endMinute = plan.startMinute
        XCTAssertEqual(plan.dailyMinutes, [540])
    }

    func testReschedulingIsIdempotentAndCancelsOnlyHydration() {
        var plan = HydrationReminderSchedule(enabled: true)
        plan.timing = .daily
        let old = plan.dailyMinutes.map(HydrationReminderSchedule.identifier)
        let pending = old + ["low-hrv-123", "deviation-456"]
        XCTAssertTrue(plan.changes(pending: pending).add.isEmpty)
        XCTAssertTrue(plan.changes(pending: pending).remove.isEmpty)

        plan.intervalMinutes = 240
        XCTAssertTrue(plan.changes(pending: pending).add.isEmpty)
        XCTAssertEqual(Set(plan.changes(pending: pending).remove),
                       Set([660, 900, 1140].map(HydrationReminderSchedule.identifier)))
        plan.startMinute = 570
        XCTAssertEqual(plan.changes(pending: pending).add, [570, 810, 1050])
        XCTAssertEqual(Set(plan.changes(pending: pending).remove), Set(old))

        plan.enabled = false
        XCTAssertTrue(plan.changes(pending: pending).add.isEmpty)
        XCTAssertEqual(Set(plan.changes(pending: pending).remove), Set(old))
    }

    func testBoundsAndPreferenceRoundTrip() throws {
        var plan = HydrationReminderSchedule(enabled: true, startMinute: 0, endMinute: 1439, intervalMinutes: 30)
        XCTAssertEqual(plan.dailyMinutes.count, 48)
        XCTAssertEqual(plan, try JSONDecoder().decode(HydrationReminderSchedule.self, from: JSONEncoder().encode(plan)))
        plan.endMinute = -1
        XCTAssertFalse(plan.isValid)
        plan.startMinute = 1441
        XCTAssertTrue(plan.dailyMinutes.isEmpty)
        plan = HydrationReminderSchedule(intervalMinutes: 0)
        XCTAssertTrue(plan.dailyMinutes.isEmpty)
    }

    private var local: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }

    private func instant(_ hour: Int, _ minute: Int = 0, day: Int = 1) -> Date {
        local.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testLatestDrinkMovesReminderAndUndoRestoresIt() {
        let plan = HydrationReminderSchedule.restored(from: nil)
        let now = instant(15)
        XCTAssertEqual(plan.nextReminder(after: instant(14, 10), now: now, calendar: local), instant(16, 10))
        XCTAssertEqual(plan.nextReminder(after: now, now: now, calendar: local), instant(17))
        XCTAssertEqual(plan.nextReminder(after: instant(14, 10), now: now, calendar: local), instant(16, 10))
        XCTAssertNil(plan.nextReminder(after: instant(13), now: now, calendar: local))
        XCTAssertNil(plan.nextReminder(after: nil, now: now, calendar: local))
        XCTAssertNil(plan.nextReminder(after: instant(16), now: now, calendar: local))
    }

    func testMorningEveningAndMidnight() {
        let plan = HydrationReminderSchedule.restored(from: nil)
        for (drink, expected) in [(instant(6), instant(9)), (instant(7), instant(9)),
                                  (instant(17), instant(19)), (instant(17, 1), instant(9, day: 2)),
                                  (instant(19), instant(9, day: 2)), (instant(23, 45), instant(9, day: 2))] {
            XCTAssertEqual(plan.nextReminder(after: drink, now: drink, calendar: local), expected)
        }
        XCTAssertNil(plan.nextReminder(after: instant(18), now: instant(10, day: 2), calendar: local))
    }

    func testLegacyDailyRequestsRemovedWithoutAffectingOtherNotifications() throws {
        let v1 = Data(#"{"enabled":true,"startMinute":480,"endMinute":1080,"intervalMinutes":60}"#.utf8)
        var plan = HydrationReminderSchedule.restored(from: v1)
        XCTAssertEqual(plan.timing, .afterDrink)
        XCTAssertEqual(plan.intervalMinutes, 120)
        XCTAssertEqual(plan.startMinute, 480)
        XCTAssertEqual(plan.endMinute, 1080)
        let diff = plan.changes(pending: ["hydration.daily.480", "low-hrv-1", "hydration.afterDrink"])
        XCTAssertTrue(diff.add.isEmpty)
        XCTAssertEqual(diff.remove, ["hydration.daily.480"])
        plan.enabled = false
        XCTAssertNil(plan.nextReminder(after: instant(12), now: instant(12), calendar: local))
        XCTAssertEqual(HydrationReminderSchedule.restored(from: try JSONEncoder().encode(plan)), plan)
        plan.enabled = true
        plan.timing = .daily
        XCTAssertNil(plan.nextReminder(after: instant(12), now: instant(12), calendar: local))
        XCTAssertEqual(HydrationReminderSchedule.restored(from: try JSONEncoder().encode(plan)), plan)
    }
}
