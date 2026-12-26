import Foundation

extension LivePressure {
    var title: String {
        switch state {
        case .waking: "刚醒或睡眠中"
        case .learning: "正在积累个人记录"
        case .stale: "等待新心率"
        case .noReading: "暂无静止心率"
        case .sleep: "可能受睡眠影响"
        default: shortTitle
        }
    }

    var symbol: String {
        switch state {
        case .steady: "waveform.path.ecg"
        case .lower: "arrow.down.right"
        case .rising, .highPulse: "arrow.up.right"
        case .elevated: "waveform.path.ecg.rectangle"
        case .waking, .sleep: "moon.stars"
        case .learning: "chart.bar"
        case .noReading, .stale: "clock"
        }
    }

    var basis: String {
        switch state {
        case .sleep, .elevated: "综合参考"
        case .steady, .lower, .rising, .highPulse: "心率估计"
        default: "压力参考"
        }
    }

    var timeText: String? {
        measuredAt?.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    func explanation(_ assessment: PressureAssessment) -> String {
        switch state {
        case .steady: return "静止心率接近平时的同一时段。"
        case .lower: return "静止心率低于个人常见范围，不能据此判断更放松。"
        case .rising: return "这次静止心率高于平时，先观察后续变化。单次升高不会触发综合提醒。"
        case .stale: return "静止心率已超过有效期，收到新读数后自动更新。"
        default: return assessment.reason
        }
    }

    static let cadenceText = "前台每 6 分钟复查已有记录，有新数据会提前更新。复查不会启动测量。心率测量满 15 分钟后不再沿用。"
    static let method = "只用苹果健康标记为静止的心率，取最近一次测量及此前 6 分钟内的中位数。与自己过去 30 天相近时段比较，至少要有 7 天记录。超出个人中间一半的范围，且与中位数相差超过 10%，才标为上浮或较低。只有心率也能显示初步估计。综合提醒还需核对实测 HRV 和睡眠。"
}
