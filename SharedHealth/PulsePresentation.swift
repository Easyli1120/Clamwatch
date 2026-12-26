import Foundation

extension PulseEstimate {
    var percentile: Int? {
        if case let .available(rank) = state { return rank }
        return nil
    }

    var differenceText: String? {
        guard let recentBPM, let referenceBPM else { return nil }
        let delta = Int(recentBPM.rounded()) - Int(referenceBPM.rounded())
        if delta == 0 { return "与平时相同" }
        return "比平时\(delta > 0 ? "高" : "低") \(abs(delta)) 次/分"
    }

    var typicalRange: String? {
        guard let lowerBPM, let upperBPM, upperBPM > lowerBPM else { return nil }
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        return "\(lowerBPM.formatted(format))–\(upperBPM.formatted(format)) 次/分"
    }

    var interpretation: String {
        switch state {
        case .noSamples:
            return "未读到静止心率。请检查心率权限，等待手表自动采样。"
        case .stale:
            return "最近 15 分钟没有新的静止心率，暂不作比较。"
        case .building:
            return "同时段有 \(comparisonDays) 天可比记录，满 \(Self.minimumDays) 天再比较。"
        case .available:
            if repeatedHigh { return "最近三个时段的静止心率都偏高。单凭心率变化无法判断压力。" }
            if highThreshold == nil { return "历史读数过于集中，仅显示差值，暂不判断是否多次偏高。" }
            if coveredWindows < 3 { return "最近三个时段中只有 \(coveredWindows) 段有记录，暂不判断变化趋势。" }
            return "最近三个时段均有记录，未达到多次偏高的条件。"
        }
    }

    var referenceGroup: String {
        guard let weekendReference else { return "全部日期" }
        return weekendReference ? "周末" : "非周末"
    }

    var measurementText: String? {
        measuredAt?.formatted(.dateTime.month().day().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    static let limitation = "心率不能单独判断心理压力。"
    static let method = "仅用同一来源、标记为静止的心率。取最近一次测量和此前 6 分钟内读数的中位数，与过去 30 天同时刻前后 2 小时比较。优先比较周末或非周末，同类不足 7 天时合并。"
    static let rangeMethod = "历史记录每 6 分钟取一次中位数。每天权重相同。平时水平是中位数，常见范围包含中间 50% 的记录。分位只表示心率在个人记录里的位置。"
    static let confirmation = "以最后一条为终点，分成 3 段，每段 6 分钟。每段的中位数和最新心率都超过个人界限，才提示多次偏高。缺一段就不提示。"
    static let thresholdMethod = "用箱线图法筛查偏高读数。界限取上四分位数加 1.5 倍四分位距与平时水平的 110% 中较高者。时间窗口和 10% 保护幅度是知息的经验规则，未经临床验证。"
}

extension HRVReference {
    var rangeText: String {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        return "\(lower.formatted(format))–\(upper.formatted(format)) ms"
    }
}
