import Foundation

/// Only a confirmed pair of measurements can trigger a notification.
struct PressureNotice: Sendable {
    let pulseDate: Date
    let hrvDate: Date
    private let milliseconds: Double

    init?(assessment: PressureAssessment, enabledAt: Date, now: Date) {
        guard assessment.shouldNotify, let pulse = assessment.pulse.measuredAt,
              let hrv = assessment.hrv,
              enabledAt.timeIntervalSinceReferenceDate.isFinite,
              max(pulse, hrv.date) > enabledAt else { return nil }
        pulseDate = pulse
        hrvDate = hrv.date
        milliseconds = hrv.value
        guard isFresh(at: now) else { return nil }
    }

    // A newer pulse can confirm the same SDNN sample, but must not create a second alert.
    var identifier: String { "pressure-\(hrvDate.timeIntervalSince1970)" }
    var title: String { "压力可能偏高" }

    var body: String {
        let time = hrvDate.formatted(date: .omitted, time: .shortened)
        let value = milliseconds < 1 ? "<1" : milliseconds.formatted(.number.precision(.fractionLength(0)))
        return "\(time) 实测 HRV \(value) ms\n静止心率持续偏高，可以歇一会儿。"
    }

    func isFresh(at now: Date) -> Bool {
        pulseDate <= now && now.timeIntervalSince(pulseDate) < PulseEstimate.freshness &&
            PressureAssessment.isFreshHRV(hrvDate, at: now)
    }

    func allowsDelivery(lastHRV: Date?, lastDelivery: Date?, intervalMinutes: Int, now: Date) -> Bool {
        guard isFresh(at: now) else { return false }
        if let lastHRV, !(hrvDate > lastHRV) { return false }
        guard let previous = lastDelivery ?? lastHRV else { return true }
        let minutes = [15, 30, 60, 120, 240].contains(intervalMinutes) ? intervalMinutes : 120
        return now.timeIntervalSince(previous) >= TimeInterval(minutes * 60)
    }
}
