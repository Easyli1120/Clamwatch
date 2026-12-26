import Foundation

/// Wall time advances the display; only HealthKit dates can advance a measurement.
struct PressureCadence {
    static let interval: TimeInterval = 6 * 60
    private(set) var next: TimeInterval = interval

    // Use elapsed monotonic time since activation. Do not replay missed intervals
    // after suspension, or let an event-driven read push back the next check.
    mutating func advance(elapsed: TimeInterval) -> Bool {
        guard elapsed.isFinite, elapsed >= next else { return false }
        next = (floor(elapsed / Self.interval) + 1) * Self.interval
        return true
    }
}
