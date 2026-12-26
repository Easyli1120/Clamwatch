import Foundation
import XCTest
@testable import CalmJournal

final class JournalDrinksTests: XCTestCase {
    private func temporaryJournal() throws -> URL {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appending(component: "habits-v1.json")
    }

    @MainActor func testLegacyJournalSurvivesFirstSaveWithNewDrink() async throws {
        let file = try temporaryJournal()
        // Literal v1 payloads fix the old wire format independently of today's encoder.
        let payloads = [#"{"water":{"milliliters":200}}"#, #"{"caffeine":{"milligrams":75}}"#,
                        #"{"mood":{"_0":"平静","context":"学习"}}"#, #"{"breathing":{"minutes":3}}"#,
                        #"{"drink":{"_0":{"kind":"other","name":"桂花乌龙","milliliters":300,"caffeineMilligrams":35}}}"#]
        let rows = payloads.enumerated().map { index, item in
            #"{"id":"\#(UUID().uuidString)","date":\#(100 - index),"item":\#(item)}"#
        }
        try Data(("[\(rows.joined(separator: ","))]").utf8).write(to: file)
        let store = JournalStore(file: file)
        XCTAssertNil(store.loadError)
        let original = store.entries
        XCTAssertEqual(store.latestDrink, original.first?.date)
        let oldTea = JournalDrink(kind: .other, name: "桂花乌龙", milliliters: 300, caffeineMilligrams: 35)
        XCTAssertEqual(original.map(\.item), [.water(milliliters: 200), .caffeine(milligrams: 75),
                                              .mood("平静", context: "学习"), .breathing(minutes: 3), .drink(oldTea)])
        let cup = JournalDrink(kind: .water, name: "水", milliliters: 350, caffeineMilligrams: nil)
        let entry = JournalEntry(date: .now, item: .drink(cup))
        XCTAssertTrue(store.save(entry))
        XCTAssertEqual(JournalStore(file: file).entries, [entry] + original)
    }

    func testDailyVolumeCombinesEachDrinkKindAndLegacyWater() {
        let now = Date(timeIntervalSinceReferenceDate: 812_000_000)
        let drinks: [(DrinkKind, Int)] = [(.water, 350), (.coffee, 250), (.other, 300), (.milk, 190), (.tea, 125)]
        var entries = drinks.map { kind, volume in
            JournalEntry(date: now, item: .drink(JournalDrink(kind: kind, name: kind.title, milliliters: volume,
                                                             caffeineMilligrams: nil)))
        }
        entries.append(JournalEntry(date: now, item: .water(milliliters: 50)))
        entries.append(JournalEntry(date: now, item: .caffeine(milligrams: 75)))
        entries.append(JournalEntry(date: now.addingTimeInterval(-36 * 3600), item: .water(milliliters: 350)))
        XCTAssertEqual(JournalTotals(entries, on: now).milliliters, 1265)
    }

    func testTodayHasNoVolumeWithOnlyEarlierDrinksOrNonVolumeEntries() {
        let now = Date(timeIntervalSinceReferenceDate: 812_000_000)
        let entries = [JournalEntry(date: now, item: .caffeine(milligrams: 75)),
                       JournalEntry(date: now, item: .mood("平静", context: "")),
                       JournalEntry(date: now, item: .breathing(minutes: 3)),
                       JournalEntry(date: now.addingTimeInterval(-36 * 3600), item: .water(milliliters: 350))]
        XCTAssertEqual(JournalTotals(entries, on: now).milliliters, 0)
    }

    @MainActor func testDamagedJournalCannotBeOverwritten() async throws {
        let file = try temporaryJournal()
        let damaged = Data("damaged".utf8)
        try damaged.write(to: file)
        let store = JournalStore(file: file)
        let entry = JournalEntry(date: .now, item: .water(milliliters: 350))
        XCTAssertNotNil(store.loadError)
        XCTAssertFalse(store.save(entry))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        try Data("[]".utf8).write(to: file)
        store.reload()
        XCTAssertNil(store.loadError)
        XCTAssertTrue(store.save(entry))
    }

    @MainActor func testFailedWriteDoesNotIncreaseIntakeAndCanBeRetried() async throws {
        let file = try temporaryJournal()
        let store = JournalStore(file: file)
        let coffee = JournalDrink(kind: .coffee, name: "咖啡", milliliters: 250, caffeineMilligrams: nil)
        let entry = JournalEntry(date: .now, item: .drink(coffee))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(store.save(entry))
        XCTAssertNotNil(store.saveError)
        XCTAssertTrue(store.entries.isEmpty)
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(store.save(entry))
        XCTAssertNil(store.saveError)
        XCTAssertTrue(store.save(entry))
        XCTAssertEqual(JournalStore(file: file).entries, [entry])
    }

    @MainActor func testUndoOnlyRemovesMatchingLatestDrinkAndPersists() async throws {
        let file = try temporaryJournal()
        let store = JournalStore(file: file)
        let old = JournalEntry(date: .now, item: .water(milliliters: 120))
        let cup = JournalDrink(kind: .water, name: "水", milliliters: 250, caffeineMilligrams: nil)
        let first = JournalEntry(date: old.date.addingTimeInterval(600), item: .drink(cup))
        let second = JournalEntry(date: old.date.addingTimeInterval(1200), item: .drink(cup))
        XCTAssertTrue(store.save(old))
        XCTAssertFalse(store.undoDrink(old.id))
        XCTAssertTrue(store.save(first))
        XCTAssertTrue(store.save(second))
        XCTAssertFalse(store.undoDrink(first.id))
        XCTAssertEqual(store.latestDrink, second.date)
        XCTAssertTrue(store.undoDrink(second.id))
        XCTAssertEqual(store.latestDrink, first.date)
        XCTAssertFalse(store.undoDrink(second.id))
        XCTAssertEqual(JournalStore(file: file).entries, [first, old])
        try Data("unreadable".utf8).write(to: file)
        store.reload()
        XCTAssertFalse(store.undoDrink(first.id))
        XCTAssertEqual(try Data(contentsOf: file), Data("unreadable".utf8))
    }

    @MainActor func testIndependentDevicesReconcileAfterOfflineEditsAndUndo() async throws {
        let watch = JournalStore(file: try temporaryJournal())
        let phone = JournalStore(file: try temporaryJournal())
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 15))!
        let tea = JournalEntry(date: now.addingTimeInterval(-120), item: .drink(
            JournalDrink(kind: .tea, name: "茶", milliliters: 350, caffeineMilligrams: nil)))
        let cup = JournalEntry(date: now, item: .drink(
            JournalDrink(kind: .water, name: "水", milliliters: 250, caffeineMilligrams: nil)))
        XCTAssertTrue(watch.save(tea))
        XCTAssertTrue(phone.save(cup))
        func exchange() throws {
            let wrist = DrinkSnapshot(entries: watch.entries, goal: 2000, now: now)
            let mobile = DrinkSnapshot(entries: phone.entries, goal: 0, now: now)
            let data = try PropertyListEncoder().encode(wrist)
            phone.receive(try PropertyListDecoder().decode(DrinkSnapshot.self, from: data))
            watch.receive(mobile)
        }
        try exchange()
        try exchange()
        XCTAssertEqual(phone.companion?.goal, 2000)
        XCTAssertEqual(watch.combined, phone.combined)
        XCTAssertEqual(watch.latestDrink, now)
        XCTAssertEqual(watch.entries, [tea])
        XCTAssertEqual(phone.entries, [cup])
        XCTAssertEqual(JournalTotals(phone.combined, on: now).milliliters, 600)
        XCTAssertTrue(phone.undoDrink(cup.id))
        try exchange()
        XCTAssertEqual(watch.combined, [tea])
        XCTAssertEqual(watch.latestDrink, tea.date)
        XCTAssertEqual(phone.combined, [tea])
    }

    func testDrinkSnapshotExcludesOtherDataAndFiltersDuplicateAndOldEntries() throws {
        let now = Date.now
        let water = JournalEntry(date: now, item: .water(milliliters: 250))
        let old = JournalEntry(date: now.addingTimeInterval(-10 * 86400), item: .water(milliliters: 500))
        let mood = JournalEntry(date: now, item: .mood("private", context: "private"))
        let state = DrinkSnapshot(entries: [water, water, old, mood], goal: 0, now: now)
        XCTAssertEqual(state.cups.map(\.id), [water.id, water.id])
        XCTAssertEqual(DrinkSnapshot.merge(local: [water], peer: state), [water])
        XCTAssertEqual(DrinkSnapshot.merge(local: [], peer: state).count, 1)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(state), as: UTF8.self).contains("private"))
    }

    @MainActor func testChangesPublishOnlyAfterSuccessfulJournalWrites() async throws {
        let file = try temporaryJournal()
        let store = JournalStore(file: file)
        var callbacks = 0
        store.onSave = { callbacks += 1 }
        let water = JournalEntry(date: .now, item: .drink(JournalDrink(kind: .water, name: "水",
                                                                        milliliters: 250, caffeineMilligrams: nil)))
        XCTAssertTrue(store.save(water))
        XCTAssertTrue(store.save(water))
        store.reload()
        store.receive(DrinkSnapshot(entries: [], goal: 0))
        XCTAssertEqual(callbacks, 1)
        XCTAssertTrue(store.undoDrink(water.id))
        XCTAssertEqual(callbacks, 2)
        try Data("invalid".utf8).write(to: file)
        store.reload()
        XCTAssertFalse(store.save(water))
        XCTAssertEqual(callbacks, 2)
    }
}
