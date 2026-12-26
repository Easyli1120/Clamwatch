import Foundation

extension PressureAssessment {
    var pauseComparison: Bool { state == .waking }

    var headline: String {
        switch state {
        case .waiting: return pulse.label
        case .collecting:
            if pulse.referenceBPM == nil { return "积累个人记录中" }
            if pulse.highThreshold == nil { return "参考范围过窄" }
            return "再等几次测量"
        case .notRepeated: return pulse.nearBaseline ? "心率接近平时" : "心率未连续偏高"
        case .waking: return "睡眠或刚醒，暂缓比较"
        case .missingHRV: return "等待同期 HRV"
        case .insufficientHRV: return "HRV 参考不足"
        case .discordant: return "两项变化不一致"
        case .missingSleep: return "睡眠参考不足"
        case .poorSleep: return "可能受睡眠影响"
        case .jointChange: return "心率偏高，HRV 偏低"
        }
    }

    var reason: String {
        switch state {
        case .waiting: return pulse.interpretation
        case .collecting: return pulse.interpretation
        case .notRepeated:
            return "静止心率没有连续三个时段超过个人界限。\(hrvLow ? "仅凭 HRV 偏低无法判断压力。" : "单次波动不触发提示。")"
        case .waking:
            return "这段记录包含睡眠或刚醒的时间，先等清醒后的静止读数。"
        case .missingHRV: return "静止心率多次偏高，暂时没有时间和来源都匹配的 HRV。"
        case .insufficientHRV: return "静止心率多次偏高，可比的历史 HRV 不足 7 天。"
        case .discordant: return "静止心率多次偏高，近期 HRV 没有一致偏低。先观察变化。"
        case .missingSleep: return "心率和 HRV 都有变化，但睡眠记录还不够，暂不发出综合提醒。"
        case .poorSleep: return "心率偏高、HRV 偏低，最近一次睡眠评分也低于平时。先结合休息情况看。"
        case .jointChange: return "静止心率连续偏高，同期 HRV 也低于个人范围。可以歇一会儿，留意自己的感受。"
        }
    }

    var hrvSummary: String {
        if pauseComparison { return "暂缓比较" }
        guard let hrv else { return "暂无同期读数" }
        let number = hrv.value.formatted(.number.precision(.fractionLength(0...1)))
        guard let reference else { return "\(number) ms · 参考不足" }
        return "\(number) ms · 平时约 \(Int(reference.center.rounded()))"
    }

    var sleepSummary: String {
        guard let score = sleep.score else { return "暂无近期完整评分" }
        guard let typical = sleep.typical else { return "\(score) 分 · \(sleep.comparisonNights)/7 晚" }
        return "\(score) 分 · 平时约 \(Int(typical.rounded()))"
    }

    var contextDetails: String {
        var lines: [String] = []
        if !pauseComparison, let hrv, let reference {
            let time = hrv.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            lines.append("HRV 测于 \(time)，以 \(reference.dayCount) 天记录对照，中间一半为 \(reference.rangeText)。")
        }
        if sleep.isComparable {
            lines.append("已与此前 \(sleep.comparisonNights) 晚的睡眠评分对照。" + (sleep.isBelowUsual ? "本次低于平时。" : ""))
        } else if sleep.score == nil {
            lines.append("请在 iPhone 睡眠页确认已授权并同步。只使用最近 20 小时内醒来的完整主睡眠评分。")
        } else {
            lines.append("再积累 \(max(0, 7 - sleep.comparisonNights)) 晚完整评分后可比较睡眠。")
        }
        return lines.joined(separator: "\n")
    }

    static let limitation = "生理变化不能单独判断心理压力。"
    static let method = """
    静止心率和 HRV 分别与过去 30 天同时刻前后 2 小时的记录比较，各需至少 7 天。排除已知的睡眠时段和醒后 30 分钟，随后需有完整的 18 分钟观察窗口。
    HRV 只用同来源的实测 SDNN，历史记录时长相差不超过 20%。同期读数要在心率窗口内或最晚在心率后 6 分钟结束，最新读数距今不足 20 分钟。所有同期读数都低于个人下四分位数和中位数的 80% 才算一致偏低。
    睡眠比较此前 21 天中至少 7 晚的完整评分。低于个人下四分位数且比中位数低至少 5 分时，先考虑睡眠影响。
    只有静止心率连续偏高、同期 HRV 一致偏低，且睡眠有足够记录可供比较、评分没有明显偏低，才符合综合提醒条件。时间和阈值是知息的产品规则，未经临床验证。
    """
}
