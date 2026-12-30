import Combine
import Foundation

enum DrinkKind: String, Codable, CaseIterable {
    case water, coffee, tea, milk, other

    var title: String {
        switch self {
        case .water: "水"
        case .coffee: "咖啡"
        case .tea: "茶"
        case .milk: "牛奶"
        case .other: "其他"
        }
    }

    var symbol: String {
        switch self {
        case .water: "drop"
        case .coffee: "cup.and.saucer"
        case .tea: "leaf"
        case .milk: "waterbottle"
        case .other: "mug"
        }
    }
}

struct JournalDrink: Codable, Equatable {
    static let defaultMilliliters = 300
    static let volumePresets = [150, 250, defaultMilliliters, 350, 500]

    let kind: DrinkKind
    let name: String
    let milliliters: Int
    let caffeineMilligrams: Int?
}

enum JournalItem: Codable, Equatable {
    case mood(String, context: String)
    case water(milliliters: Int)
    case caffeine(milligrams: Int)
    case breathing(minutes: Int)
    case drink(JournalDrink)
}

struct JournalEntry: Codable, Equatable {
    var id = UUID()
    let date: Date
    let item: JournalItem
}

struct JournalTotals {
    private(set) var milliliters = 0

    init(_ entries: [JournalEntry], on date: Date, calendar: Calendar = .current) {
        for entry in entries where calendar.isDate(entry.date, inSameDayAs: date) {
            switch entry.item {
            case .water(let volume): milliliters += volume
            case .drink(let drink): milliliters += drink.milliliters
            case .caffeine, .mood, .breathing: break
            }
        }
    }
}

@MainActor
final class JournalStore: ObservableObject {
    static let shared = JournalStore()
    @Published private(set) var companion: DrinkSnapshot?
    @Published var syncIssue: String?
    var onSave: (() -> Void)?

    var combined: [JournalEntry] { DrinkSnapshot.merge(local: entries, peer: companion) }
    func receive(_ snapshot: DrinkSnapshot?) {
        if companion != snapshot { companion = snapshot }
    }

    @Published private(set) var entries: [JournalEntry] = []
    @Published private(set) var loadError: String?
    @Published private(set) var saveError: String?
    private let file: URL

    init(file: URL = URL.applicationSupportDirectory.appending(path: "Journal/habits-v1.json")) {
        self.file = file
        reload()
    }

    var latestDrink: Date? {
        combined.compactMap { entry -> Date? in
            switch entry.item {
            case .water(let volume) where volume > 0: entry.date
            case .drink(let drink) where drink.milliliters > 0: entry.date
            default: nil
            }
        }.max()
    }

    #if DEBUG && targetEnvironment(simulator) && os(iOS)
    init(demo: [JournalEntry]) {
        file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        entries = demo
        companion = DrinkSnapshot(entries: [], goal: 2000)
    }
    #endif

    func reload() {
        do {
            entries = try JSONDecoder().decode([JournalEntry].self, from: Data(contentsOf: file))
            loadError = nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            entries = []
            loadError = nil
        } catch {
            loadError = "读取记录失败。请解锁手表后重试。\n\(error.localizedDescription)"
        }
    }

    func save(_ entry: JournalEntry) -> Bool {
        guard loadError == nil else { return false }
        if entries.contains(where: { $0.id == entry.id }) {
            saveError = nil
            return true
        }
        return persist([entry] + entries)
    }

    // An undo belongs to the exact drink just added by this view, never an older record.
    func undoDrink(_ id: UUID) -> Bool {
        guard loadError == nil, let latest = entries.first, latest.id == id,
              case .drink = latest.item else { return false }
        return persist(Array(entries.dropFirst()))
    }

    private func persist(_ updated: [JournalEntry]) -> Bool {
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try directory.setResourceValues(attributes)
            try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtection])
            entries = updated
            saveError = nil
            onSave?()
            return true
        } catch {
            saveError = "保存失败，请重试。\n\(error.localizedDescription)"
            return false
        }
    }
}
