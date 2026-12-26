import Foundation

struct SleepScore: Sendable {
    struct Component: Sendable {
        let value: Double
        let points: Int

        init(_ value: Double, fraction: Double) {
            self.value = value
            self.points = max(1, Int((100 * max(0, min(1, fraction))).rounded()))
        }
    }

    enum UnavailableReason: Equatable, Sendable {
        case shortSleep, incomplete, conflictingStages, missingTime, insufficientStages, missingBoutData
    }

    private(set) var duration: Component?
    private(set) var longInterruptions: Component?
    private(set) var continuity: Component?
    private(set) var actualSleep: Component?
    private(set) var rem: Component?
    private(set) var deep: Component?
    private(set) var unavailableReason: UnavailableReason?

    private var scoredComponents: [Component] { [duration, longInterruptions, continuity, actualSleep, rem, deep].compactMap { $0 } }
    var availableCount: Int { scoredComponents.count }

    var total: Int? {
        let components = scoredComponents
        guard components.count == 6 else { return nil }
        return Int((Double(components.reduce(0) { $0 + $1.points }) / 6).rounded())
    }

    static func evaluate(_ night: MainSleepSession, targetHours: Double = 8) -> SleepScore {
        let window = night.end.timeIntervalSince(night.start)
        var result = SleepScore()
        if !night.isComplete { result.unavailableReason = .incomplete }
        else if night.hasConflicts { result.unavailableReason = .conflictingStages }
        else if night.hasSignificantGap { result.unavailableReason = .missingTime }
        else if !night.isMainSleep || window <= 0 { result.unavailableReason = .shortSleep }
        guard result.unavailableReason == nil else { return result }

        // Polar publishes the six equal weights and the adult reference values. The conversions below
        // are local to this app. All three percentages use onset to final wake, including interruptions.
        let target = targetHours.isFinite && targetHours > 0 ? targetHours : 8
        result.duration = Component(window, fraction: window / (target * 3600))
        guard !night.isManual && (night.continuityAvailable || night.awakeDuration > 0.001) else {
            result.unavailableReason = .insufficientStages
            return result
        }
        // Beyond this tolerance, missing time could materially change stability and stage percentages.
        // Smaller gaps never contribute to measured sleep, waking time, or any stage.
        let unknown = max(night.unobservedDuration, night.ambiguousSleepWakeDuration)
        guard unknown <= min(5 * 60, window * 0.02) + 0.001 else {
            result.unavailableReason = .missingTime
            return result
        }
        let actual = min(1, night.asleepDuration / window)
        result.actualSleep = Component(actual, fraction: actual)

        // An old cache stores total waking time but not its pattern. Recover only facts forced by that total.
        let uninterrupted = night.awakeDuration <= 0.001 && unknown <= 0.001
        let longWake = night.longInterruptionDuration ?? (night.awakeDuration <= 60 && unknown <= 0.001 ? 0 : nil)
        if let longWake {
            result.longInterruptions = Component(longWake, fraction: 1 - longWake / 3600)
        }
        if let concentration = night.sleepBoutConcentration ?? (uninterrupted ? 1 : nil) {
            result.continuity = Component(1 + 4 * concentration, fraction: concentration)
        }

        // Ambiguous and unstaged sleep count toward actual sleep, never toward a named phase.
        let uniquelyStaged = night.stagedDuration - night.ambiguousStageDuration
        if uniquelyStaged + 0.001 >= 0.95 * night.asleepDuration {
            let stages = night.stageDurations
            func stage(_ seconds: TimeInterval?, target: Double) -> Component? {
                guard let seconds else { return nil }
                let proportion = seconds / window
                return Component(proportion, fraction: 1 - abs(proportion - target) / target)
            }
            result.rem = stage(stages[.rem], target: 0.25)
            result.deep = stage(stages[.deep], target: 0.17)
        }
        if result.continuity == nil || result.longInterruptions == nil { result.unavailableReason = .missingBoutData }
        else if result.rem == nil || result.deep == nil { result.unavailableReason = .insufficientStages }
        return result
    }
}
