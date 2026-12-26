import Foundation
import XCTest
@testable import CalmCore

final class MainSleepSessionsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func hour(_ hour: Double) -> Date {
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 1, day: 10))!
        return midnight.addingTimeInterval(hour * 3600)
    }

    private func row(_ from: Double, _ to: Double, _ stage: SleepRecordStage = .core,
                     source: String = "watch", manual: Bool = false, native: Bool = false) -> SleepRecord {
        SleepRecord(interval: DateInterval(start: hour(from), end: hour(to)), stage: stage,
                    sourceID: source, sourceName: source, isManual: manual, isNativeWatch: native)
    }

    private func nights(_ records: [SleepRecord], from: Double = 0, to: Double = 55) -> [MainSleepSession] {
        MainSleepSessions.build(records, observed: DateInterval(start: hour(from), end: hour(to)), calendar: calendar)
    }

    func testChoosesOneAutomaticSourceAcrossMidnightAndKeepsManualOnlyAsFallback() throws {
        let input = [row(22, 30, .unspecified, source: "coarse"), row(22, 26), row(22, 26), row(26, 29, .rem),
                     row(36, 37), row(20, 31, .core, source: "manual", manual: true)]
        let results = nights(input)
        XCTAssertEqual(results.count, 1)
        let night = try XCTUnwrap(results.first)
        XCTAssertEqual(night.day, hour(24))
        XCTAssertEqual(night.sourceName, "watch")
        XCTAssertEqual(night.asleepDuration, 7 * 3600)
        XCTAssertTrue(night.isComplete)
        XCTAssertTrue(night.continuityAvailable)
        let manualNight = try XCTUnwrap(nights([row(12, 13), row(19, 23, manual: true)]).first)
        XCTAssertTrue(manualNight.isManual)
        XCTAssertEqual(manualNight.asleepDuration, 4 * 3600)
    }

    func testRecordedAwakeningBridgesLongIntervalWithoutCountingItAsSleep() throws {
        let wake = 26 + 70.0 / 60
        let records = [row(22, 26), row(26, 26.25, .awake), row(26.25, wake, .awake), row(wake, wake + 3.5)]
        let night = try XCTUnwrap(nights(records).first)
        XCTAssertEqual(night.asleepDuration, 7.5 * 3600, accuracy: 0.01)
        XCTAssertEqual(night.awakeDuration, 70 * 60, accuracy: 0.01)
        XCTAssertEqual(night.awakeningCount, 1)
        XCTAssertEqual(night.unobservedDuration, 0, accuracy: 0.01)
        XCTAssertTrue(night.continuityAvailable)
    }

    func testTimelineUsesOneSourceSkipsAmbiguityAndStaysOffWatch() throws {
        let records = [row(21.9, 22, .awake), row(22, 24), row(23, 24), row(23.5, 23.75, .deep),
                       row(24, 24.1, .awake), row(24.1, 26, .rem), row(26.1, 28, .deep),
                       row(28, 28.2, .awake), row(23, 25, .core, source: "other")]
        let night = try XCTUnwrap(nights(records).first)
        XCTAssertEqual(night.stageSpans, [
            .init(stage: .awake, start: hour(21.9), end: hour(22)),
            .init(stage: .core, start: hour(22), end: hour(23.5)),
            .init(stage: .core, start: hour(23.75), end: hour(24)),
            .init(stage: .awake, start: hour(24), end: hour(24.1)),
            .init(stage: .rem, start: hour(24.1), end: hour(26)),
            .init(stage: .deep, start: hour(26.1), end: hour(28)),
            .init(stage: .awake, start: hour(28), end: hour(28.2))
        ])
        let data = try PropertyListEncoder().encode(night)
        let summary = try PropertyListDecoder().decode(MainSleepSession.self, from: data)
        XCTAssertTrue(summary.stageSpans.isEmpty)
        XCTAssertEqual(summary.stageDurations, night.stageDurations)
        XCTAssertEqual(SleepScore.evaluate(summary).total, SleepScore.evaluate(night).total)
    }

    func testOneUnchangingStageCannotEstablishUninterruptedSleep() throws {
        let flat = try XCTUnwrap(nights([row(22, 30), row(22, 30)]).first)
        XCTAssertEqual(flat.asleepDuration, 8 * 3600)
        XCTAssertFalse(flat.hasObservedStateChanges)
        XCTAssertFalse(flat.continuityAvailable)
        let waking = try XCTUnwrap(nights([row(22, 26), row(26, 26.25, .awake), row(26.25, 30)]).first)
        XCTAssertTrue(waking.hasObservedStateChanges)
        XCTAssertTrue(waking.continuityAvailable)
    }

    func testLatestShortSleepKeepsItsDateWithoutHidingTheLastScorableNight() throws {
        let records = MainSleepSessions.sleepRecords(
            [row(22, 26), row(26, 30, .deep), row(55, 55.75)],
            observed: DateInterval(start: hour(0), end: hour(60)), calendar: calendar)
        XCTAssertEqual(records.map(\.day), [hour(48), hour(24)])
        let preferred = try XCTUnwrap(MainSleepSessions.preferredRecord(in: records))
        XCTAssertEqual(preferred.day, hour(24))
        XCTAssertNotNil(SleepScore.evaluate(preferred).total)
        XCTAssertEqual(MainSleepSessions.preferredRecord(in: [records[0]])?.day, hour(48))
    }

    func testMissingTimeIsNotAnAwakeningOrCompleteContinuousSleep() throws {
        let gap = try XCTUnwrap(nights([row(22, 25), row(25.5, 30)]).first)
        XCTAssertEqual(gap.unobservedDuration, 1800)
        XCTAssertEqual(gap.awakeningCount, 0)
        XCTAssertTrue(gap.hasSignificantGap)
        XCTAssertFalse(gap.continuityAvailable)
        let fragment = try XCTUnwrap(nights([row(22, 26), row(28, 31)]).first)
        XCTAssertTrue(fragment.hasNearbyFragments)
        XCTAssertTrue(fragment.hasSignificantGap)
        XCTAssertFalse(fragment.continuityAvailable)
    }

    func testIncompleteBoundariesAndCoarseOrConflictingSources() throws {
        XCTAssertFalse(try XCTUnwrap(nights([row(22, 29)], from: 23).first).isComplete)
        XCTAssertFalse(try XCTUnwrap(nights([row(22, 29)], from: 21.5).first).isComplete)
        XCTAssertFalse(try XCTUnwrap(nights([row(22, 29)], to: 29.25).first).isComplete)
        let coarse = try XCTUnwrap(nights([row(22, 30, .unspecified), row(24, 26, source: "brief")]).first)
        XCTAssertEqual(coarse.asleepDuration, 8 * 3600)
        XCTAssertFalse(coarse.continuityAvailable)
        let conflict = try XCTUnwrap(nights([row(22, 29, .core), row(23, 24, .deep), row(26, 27, .awake)]).first)
        XCTAssertTrue(conflict.hasConflicts)
        XCTAssertFalse(conflict.continuityAvailable)
        XCTAssertEqual(conflict.asleepDuration, 6 * 3600)
        XCTAssertEqual(conflict.awakeDuration, 0)
    }

    func testDaytimeMainSleepCanCrossNoonAndDSTUsesElapsedTime() throws {
        let daySleep = try XCTUnwrap(nights([row(30, 34), row(34, 38, .deep)]).first)
        XCTAssertEqual(daySleep.day, hour(24))
        XCTAssertEqual(daySleep.asleepDuration, 8 * 3600)
        var local = calendar
        local.timeZone = TimeZone(identifier: "America/New_York")!
        let start = local.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23))!
        let end = local.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 7))!
        let record = SleepRecord(interval: DateInterval(start: start, end: end), stage: .unspecified,
                                 sourceID: "watch", sourceName: "watch", isManual: false)
        let window = DateInterval(start: start.addingTimeInterval(-7200), end: end.addingTimeInterval(7200))
        let changedClock = try XCTUnwrap(MainSleepSessions.build([record], observed: window, calendar: local).first)
        XCTAssertEqual(changedClock.day, local.startOfDay(for: end))
        XCTAssertEqual(changedClock.asleepDuration, 7 * 3600)
    }

    func testOneDaytimeSleepAcrossNoonCanProvideAllSixComponents() throws {
        let latest = try XCTUnwrap(nights([row(7, 11), row(11, 12, .awake), row(12, 15.5, .rem)]).first)
        let score = SleepScore.evaluate(latest)
        XCTAssertEqual(latest.asleepDuration, 7.5 * 3600)
        XCTAssertEqual(score.duration?.value, 8.5 * 3600)
        XCTAssertEqual(score.longInterruptions?.value, 3600)
        XCTAssertEqual(score.continuity?.points, 71)
        XCTAssertEqual(score.actualSleep?.points, 88)
        XCTAssertEqual(score.rem?.points, 35)
        XCTAssertEqual(score.deep?.value, 0)
        XCTAssertEqual(score.total, 49)
    }

    func testStageDurationsIncludeOnlyMeasuredAwakeAtBoundaries() throws {
        let rows = [row(21, 21.25, .awake), row(21.5, 21.75, .awake), row(21.75, 22, .awake),
                    row(22, 24), row(22, 24), row(24, 25, .deep), row(25, 26, .rem),
                    row(26, 26.25, .awake), row(26.25, 27.25, .deep), row(27.25, 27.5, .awake),
                    row(28, 28.25, .awake)]
        let record = try XCTUnwrap(nights(rows).first)
        XCTAssertEqual(record.stageDurations[.core], 7200)
        XCTAssertEqual(record.stageDurations[.deep], 7200)
        XCTAssertEqual(record.stageDurations[.rem], 3600)
        XCTAssertEqual(record.stageDurations[.awake], 3600)
        XCTAssertEqual(record.awakeDuration, 900)
        XCTAssertEqual(record.awakeningCount, 1)
        XCTAssertEqual(record.asleepDuration, 5 * 3600)
    }

    func testWakeCountJoinsSamplesAndRequiresMoreThanFiveMinutes() throws {
        let rows = [row(22, 24), row(24, 24 + 120.0 / 3600, .awake),
                    row(24 + 120.0 / 3600, 24 + 300.0 / 3600, .awake), row(24 + 300.0 / 3600, 26),
                    row(26, 26 + 300.0 / 3600, .awake), row(26 + 300.0 / 3600, 26 + 301.0 / 3600, .awake),
                    row(26 + 301.0 / 3600, 30)]
        let night = try XCTUnwrap(nights(rows).first)
        XCTAssertEqual(night.awakeDuration, 601)
        XCTAssertEqual(night.awakeningCount, 1)
    }

    func testStageConflictsAndUnspecifiedDoNotInflateDurationOrInventZero() throws {
        let rows = [row(22, 24), row(23, 25, .deep), row(24.5, 25.5, .awake), row(25.5, 27.5, .rem),
                    row(27.5, 28.5, .unspecified)]
        let record = try XCTUnwrap(nights(rows).first)
        XCTAssertTrue(record.hasConflicts)
        XCTAssertEqual(record.stageDurations[.core], 3600)
        XCTAssertEqual(record.stageDurations[.deep], 1800)
        XCTAssertEqual(record.stageDurations[.awake], 1800)
        XCTAssertEqual(record.stageDurations[.rem], 7200)
        let coarse = try XCTUnwrap(nights([row(22, 30, .unspecified)]).first)
        XCTAssertTrue(coarse.stageDurations.isEmpty)
        let missing = try XCTUnwrap(nights([row(22, 24), row(24, 25, .deep), row(25.2, 30)]).first)
        XCTAssertNil(missing.stageDurations[.rem])
        let complete = try XCTUnwrap(nights([row(22, 24), row(24, 27, .deep)]).first)
        XCTAssertEqual(complete.stageDurations[.rem], 0)
        XCTAssertEqual(complete.stageDurations[.awake], 0)
    }

    func testOverlappingSleepStagesPreserveSleepTimeWithoutAssigningTheOverlap() throws {
        let rows = [row(22, 27), row(25, 28, .deep), row(28, 30, .rem)]
        let night = try XCTUnwrap(nights(rows).first)
        XCTAssertEqual(night.asleepDuration, 8 * 3600)
        XCTAssertEqual(night.ambiguousStageDuration, 2 * 3600)
        XCTAssertEqual(night.stageDurations[.core], 3 * 3600)
        XCTAssertEqual(night.stageDurations[.deep], 3600)
        XCTAssertEqual(night.stageDurations[.rem], 2 * 3600)
        XCTAssertEqual(night.stageDurations[.awake], 0)
        XCTAssertFalse(night.hasConflicts)
        XCTAssertEqual(SleepScore.evaluate(night).actualSleep?.points, 100)
        XCTAssertNil(SleepScore.evaluate(night).total)

        let coincident = try XCTUnwrap(nights([row(22, 30), row(22, 30, .deep)]).first)
        XCTAssertEqual(coincident.asleepDuration, 8 * 3600)
        XCTAssertNil(coincident.stageDurations[.core])
        XCTAssertNil(coincident.stageDurations[.deep])
        XCTAssertFalse(coincident.hasObservedStateChanges)
        let score = SleepScore.evaluate(coincident)
        XCTAssertNil(score.total)
        XCTAssertEqual(score.duration?.points, 100)
    }

    func testSmallStageOverlapStillScoresSixItemsUsingOnlyExclusiveStageMinutes() throws {
        let night = try XCTUnwrap(nights([row(22, 26.05), row(26, 28, .deep), row(28, 30, .rem)]).first)
        XCTAssertEqual(night.ambiguousStageDuration, 180, accuracy: 0.001)
        let score = SleepScore.evaluate(night)
        XCTAssertEqual(try XCTUnwrap(score.deep).value, (2 * 3600 - 180) / (8.0 * 3600), accuracy: 0.000001)
        XCTAssertEqual(score.actualSleep?.value, 1)
        XCTAssertEqual(score.availableCount, 6)
        XCTAssertNotNil(score.total)
    }

    func testGapAddsNeitherWakingTimeNorABreakAndLargerGapLeavesOnlyDuration() throws {
        func reading(gapMinutes: Double) throws -> SleepScore {
            let rows = [row(22, 24), row(24 + gapMinutes / 60, 26, .deep), row(26, 28, .rem)]
            return SleepScore.evaluate(try XCTUnwrap(nights(rows).first))
        }
        let small = try reading(gapMinutes: 2)
        XCTAssertEqual(small.longInterruptions?.value, 0)
        XCTAssertEqual(small.continuity?.value, 5)
        XCTAssertEqual(try XCTUnwrap(small.actualSleep).value, 358.0 / 360, accuracy: 0.000001)
        XCTAssertNotNil(small.total)
        let larger = try reading(gapMinutes: 6)
        XCTAssertEqual(larger.availableCount, 1)
        XCTAssertEqual(larger.unavailableReason, .missingTime)
        XCTAssertNil(larger.total)
    }

    func testFiveDisputedSleepWakeMinutesStayOutsideBothConfirmedSleepAndInterruptions() throws {
        func sample(conflictSeconds: Double) throws -> MainSleepSession {
            let rows = [row(22, 26), row(26 - conflictSeconds / 3600, 26.5, .awake), row(26.5, 30, .rem)]
            return try XCTUnwrap(nights(rows).first)
        }
        let minor = try sample(conflictSeconds: 300)
        XCTAssertEqual(minor.ambiguousSleepWakeDuration, 300, accuracy: 0.001)
        XCTAssertEqual(minor.asleepDuration, 7.5 * 3600 - 300)
        XCTAssertEqual(minor.awakeDuration, 30 * 60)
        XCTAssertEqual(minor.stageDurations[.awake], 30 * 60)
        XCTAssertNil(minor.stageDurations[.deep])
        let guarded = SleepScore.evaluate(minor)
        XCTAssertEqual(guarded.longInterruptions?.value, 30 * 60)
        XCTAssertEqual(guarded.actualSleep?.value, minor.asleepDuration / (8 * 3600))
        XCTAssertNil(guarded.deep)
        XCTAssertNil(guarded.total)

        let severe = SleepScore.evaluate(try sample(conflictSeconds: 301))
        XCTAssertEqual(severe.unavailableReason, .conflictingStages)
        XCTAssertNil(severe.total)
        XCTAssertEqual(severe.availableCount, 0)
        let split = try XCTUnwrap(nights([row(22, 28), row(24, 24.05, .awake), row(25, 25.05, .awake)]).first)
        XCTAssertTrue(split.hasConflicts)
    }

    func testLatestConflictingNightIsShownEvenWhenNoMinutesCanBeConfirmed() throws {
        let records = MainSleepSessions.sleepRecords(
            [row(22, 26), row(26, 30, .deep), row(46, 54), row(46, 54, .awake)],
            observed: DateInterval(start: hour(0), end: hour(56)), calendar: calendar)
        let selected = try XCTUnwrap(MainSleepSessions.preferredRecord(in: records))
        XCTAssertEqual(selected.day, hour(48))
        XCTAssertTrue(selected.stageDurations.isEmpty)
        XCTAssertFalse(selected.isMainSleep)
        XCTAssertEqual(SleepScore.evaluate(selected).unavailableReason, .conflictingStages)
    }

    func testIndependentCoarsePhoneIntervalCanRecoverDurationOfASeriouslyConflictedNight() throws {
        let rows = [row(22, 30, .core, native: true), row(25, 25.5, .awake, native: true),
                    row(23, 29.5, .unspecified, source: "phone")]
        let selected = try XCTUnwrap(nights(rows).first)
        XCTAssertEqual(selected.sourceName, "phone")
        XCTAssertEqual(selected.asleepDuration, 6.5 * 3600)
        XCTAssertTrue(selected.stageDurations.isEmpty)
        let score = SleepScore.evaluate(selected)
        XCTAssertEqual(score.duration?.points, 81)
        XCTAssertNil(score.total)
    }

    func testPhoneManualSleepHasOnlyDurationAndNeverAddsToAutomaticSleep() throws {
        let manual = [row(22, 26, .unspecified, source: "phone", manual: true),
                      row(24, 27, .unspecified, source: "phone", manual: true)]
        let entered = try XCTUnwrap(nights(manual).first)
        XCTAssertTrue(entered.isManual)
        XCTAssertEqual(entered.asleepDuration, 5 * 3600)
        XCTAssertTrue(entered.stageDurations.isEmpty)
        let estimate = SleepScore.evaluate(entered)
        XCTAssertEqual(estimate.duration?.points, 63)
        XCTAssertNil(estimate.continuity)
        XCTAssertEqual(estimate.availableCount, 1)

        let automatic = [row(23, 25, .core, source: "phone"), row(25, 26.5, .rem, source: "phone")]
        let observed = try XCTUnwrap(nights(manual + automatic).first)
        XCTAssertFalse(observed.isManual)
        XCTAssertEqual(observed.asleepDuration, 3.5 * 3600)
        XCTAssertEqual(observed.ambiguousStageDuration, 0)
        let tagged = try XCTUnwrap(nights([row(22, 25, .core, manual: true), row(25, 28, .rem, manual: true)]).first)
        XCTAssertEqual(tagged.stageDurations[.rem], 3 * 3600)
        XCTAssertFalse(tagged.continuityAvailable)
        XCTAssertNil(tagged.stageDurations[.awake])
    }

    func testCodablePhoneSnapshotKeepsOverlapAndStageEvidence() throws {
        let night = try XCTUnwrap(nights([row(22, 26), row(25, 27, .rem), row(27, 29, .deep)]).first)
        let data = try JSONEncoder().encode([night])
        let restored = try XCTUnwrap(JSONDecoder().decode([MainSleepSession].self, from: data).first)
        XCTAssertEqual(restored.stageDurations, night.stageDurations)
        XCTAssertEqual(restored.ambiguousStageDuration, 3600)
        XCTAssertEqual(restored.asleepDuration, night.asleepDuration)
        XCTAssertEqual(restored.sleepBoutConcentration, 1)
        XCTAssertEqual(SleepScore.evaluate(restored).actualSleep?.points, 100)
        XCTAssertNil(SleepScore.evaluate(restored).total)
    }

    func testNativeStagingWinsForSameSleepAndShortSleepStaysOutOfHistory() throws {
        let observed = DateInterval(start: hour(0), end: hour(55))
        let short = [row(24, 24.5, native: true), row(24.5, 25, .deep, native: true)]
        let sameSleep = short + [row(22, 31, .unspecified, source: "app")]
        let watch = try XCTUnwrap(MainSleepSessions.sleepRecords(sameSleep, observed: observed, calendar: calendar).first)
        XCTAssertTrue(watch.isNativeWatch)
        XCTAssertEqual(watch.stageDurations[.core], 1800)
        XCTAssertEqual(watch.stageDurations[.deep], 1800)
        XCTAssertFalse(watch.isMainSleep)
        XCTAssertTrue(nights(sameSleep).isEmpty)
        let laterNap = [row(36, 36.5, native: true), row(36.5, 37, .rem, native: true)]
        let differentSleep = [row(22, 30, .unspecified, source: "app")] + laterNap
        XCTAssertEqual(nights(differentSleep).first?.sourceName, "app")
    }

    func testNativeSourceRequiresSystemWriterAndWatchHardware() {
        XCTAssertTrue(SleepRecord.isNativeWatchSource(bundleID: "com.apple.health.device", productType: "Watch8,5", deviceModel: nil))
        XCTAssertTrue(SleepRecord.isNativeWatchSource(bundleID: "com.apple.sleep", productType: nil, deviceModel: "Apple Watch"))
        XCTAssertFalse(SleepRecord.isNativeWatchSource(bundleID: "com.example.tracker", productType: "Watch8,5", deviceModel: "Watch"))
        XCTAssertFalse(SleepRecord.isNativeWatchSource(bundleID: "com.apple.Health", productType: "iPhone18,1", deviceModel: "iPhone"))
    }
}
