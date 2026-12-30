import Foundation

/// Phone replies and the application context carry the same snapshot. Only the
/// first delivery can complete a request. An unchanged drink context cannot.
struct SleepSyncState {
    private(set) var pending: UUID?
    private(set) var latest: Date?

    mutating func begin() -> UUID? {
        guard pending == nil else { return nil }
        let id = UUID()
        pending = id
        return id
    }

    @discardableResult
    mutating func finish(_ id: UUID) -> Bool {
        guard pending == id else { return false }
        pending = nil
        return true
    }

    mutating func accept(_ generatedAt: Date, replyTo id: UUID? = nil) -> Bool {
        if let id, pending != id { return false }
        guard latest.map({ generatedAt > $0 }) ?? true else { return false }
        latest = generatedAt
        pending = nil
        return true
    }
}
