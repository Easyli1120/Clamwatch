import Foundation

/// Overnight summaries computed from the paired iPhone's read-only sleepAnalysis query.
struct PhoneSleepSnapshot: Codable, Sendable {
    let generatedAt: Date
    let records: [MainSleepSession]
    let message: String?
}
