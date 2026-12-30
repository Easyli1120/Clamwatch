import Foundation

/// A short-window display only. Notification decisions stay in PressureAssessment.
struct LivePressure: Equatable, Sendable {
    enum State: Equatable, Sendable {
        case noReading, stale, learning, waking
        case steady, lower, rising, highPulse, sleep, elevated
    }

    let state: State
    let measuredAt: Date?
    private(set) var referenceValue: Int?
    var isPrevious: Bool { state == .stale && referenceValue != nil }

    init(assessment: PressureAssessment, now: Date = .now) {
        let pulse = assessment.pulse
        measuredAt = pulse.measuredAt
        if assessment.state == .waking { state = .waking; return }
        guard let time = pulse.measuredAt, time <= now else { state = .noReading; return }
        guard now.timeIntervalSince(time) < PulseEstimate.freshness,
              let bpm = pulse.recentBPM else {
            state = .stale
            if now.timeIntervalSince(time) < PulseEstimate.previousLimit {
                referenceValue = pulse.relativeLoad ?? assessment.previousReferenceValue
            }
            return
        }
        guard let center = pulse.referenceBPM, let lower = pulse.lowerBPM, let upper = pulse.upperBPM
        else { state = .learning; return }
        referenceValue = pulse.relativeLoad

        // An isolated reading can describe the pulse. It cannot confirm elevated load.
        let hrvFresh = assessment.hrv.map { PressureAssessment.isFreshHRV($0.date, at: now) } ?? false
        if assessment.state == .jointChange && hrvFresh {
            state = .elevated
        } else if assessment.state == .poorSleep && hrvFresh {
            state = .sleep
        } else if bpm > max(upper, center * 1.10) {
            state = pulse.repeatedHigh ? .highPulse : .rising
        } else if bpm < min(lower, center * 0.90) {
            state = .lower
        } else {
            state = .steady
        }
    }

    var hasEstimate: Bool {
        switch state {
        case .steady, .lower, .rising, .highPulse, .sleep, .elevated: true
        default: false
        }
    }

    var shortTitle: String {
        switch state {
        case .noReading: "暂无心率"
        case .stale: "待更新"
        case .learning: "积累中"
        case .waking: "睡眠前后"
        case .steady: "平稳"
        case .lower: "心率较低"
        case .rising: "心率上浮"
        case .highPulse: "心率偏高"
        case .sleep: "留意睡眠"
        case .elevated: "负荷偏高"
        }
    }
}
