import SwiftUI

struct PhonePulseView: View {
    let samples: [TimedValue]
    let hrv: [TimedValue]?
    @ObservedObject var sleep: PhoneSleepSync
    @State private var expanded = false
    @ScaledMetric(relativeTo: .largeTitle) private var referenceSize: CGFloat = 64

    var body: some View {
        TimelineView(.periodic(from: samples.last?.date ?? .now, by: 60)) { _ in
            let now = Date.now
            let assessment = PressureAssessment(sedentary: samples, hrv: hrv ?? [],
                nights: sleep.latest?.records ?? [], now: now)
            let live = LivePressure(assessment: assessment, now: now)
            VStack(alignment: .leading, spacing: 14) {
                summary(assessment, live: live)
                context(assessment)
            }
        }
    }

    private func summary(_ result: PressureAssessment, live: LivePressure) -> some View {
        let estimate = result.pulse
        let time = live.measuredAt.flatMap { date in
            Calendar.current.isDateInToday(date) ? live.timeText : estimate.measurementText
        }
        return VStack(alignment: .leading, spacing: 10) {
            let title = Text(live.referenceTitle).font(.headline)
            if let time {
                let stamp = Text("静止心率测于 \(time)").font(.footnote.monospacedDigit())
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        title.fixedSize()
                        Spacer(minLength: 0)
                        stamp.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        title
                        stamp
                    }
                }
                .foregroundStyle(PhoneStyle.mint)
            } else {
                title.foregroundStyle(PhoneStyle.mint)
            }
            if let value = live.referenceValue {
                let number = Text("\(value)")
                    .font(.system(size: referenceSize, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(Color.white.opacity(live.isPrevious ? 0.8 : 1))
                    .accessibilityLabel("\(live.referenceTitle) \(value)")
                    .accessibilityIdentifier("phonePressureValue")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) {
                        number.fixedSize()
                        status(live).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        number
                        status(live)
                    }
                }
                Text(LivePressure.scaleText).font(.footnote).foregroundStyle(.white.opacity(0.83))
            } else {
                status(live)
            }
            if result.state == .missingHRV && hrv == nil {
                Text("静止心率多次偏高，正在读取同期 HRV。").font(.subheadline)
            } else {
                Text(live.explanation(result)).font(.subheadline).lineSpacing(3)
            }
            if let bpm = estimate.recentBPM {
                Divider().overlay(.white.opacity(0.2))
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        pulseReading(bpm)
                        Spacer(minLength: 0)
                        if live.hasEstimate { difference(estimate) }
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        pulseReading(bpm)
                        if live.hasEstimate { difference(estimate) }
                    }
                }
                .monospacedDigit()
            }
            if live.referenceValue == nil {
                Text(PressureAssessment.limitation).font(.footnote).foregroundStyle(.white.opacity(0.83))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(PhoneStyle.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func status(_ live: LivePressure) -> some View {
        HStack(spacing: 8) {
            Image(systemName: live.symbol)
                .font(.title3.weight(.medium)).foregroundStyle(PhoneStyle.mint)
                .accessibilityHidden(true)
            Text(live.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phonePressureStatus")
        }
    }

    private func pulseReading(_ bpm: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("静止心率").font(.subheadline)
            Text("\(Int(bpm.rounded()))").font(.system(.title2, design: .rounded, weight: .semibold))
            Text("次/分").font(.subheadline).foregroundStyle(.white.opacity(0.8))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phonePulseBPM")
    }

    @ViewBuilder private func difference(_ estimate: PulseEstimate) -> some View {
        if let delta = estimate.differenceText {
            Text(delta).font(.headline).foregroundStyle(PhoneStyle.mint)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phonePulseDifference")
        }
    }

    private func context(_ result: PressureAssessment) -> some View {
        let estimate = result.pulse
        return VStack(alignment: .leading, spacing: 12) {
            if !result.pauseComparison, let value = estimate.referenceBPM {
                factor("个人心率", "\(Int(value.rounded())) 次/分 · \(estimate.comparisonDays) 天")
            }
            factor("同期 HRV", hrv == nil && !result.pauseComparison ? "正在读取…" : result.hrvSummary)
            factor("最近睡眠", result.sleepSummary)
            Divider()
            DisclosureGroup("为什么这样判断？", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 12) {
                    if estimate.recentBPM != nil {
                        LabeledContent("6 分钟内的静止心率", value: "\(estimate.sampleCount) 条")
                    }
                    if !result.pauseComparison, let range = estimate.typicalRange {
                        LabeledContent("静止心率中间一半", value: range)
                    }
                    if !result.pauseComparison, let rank = estimate.percentile {
                        LabeledContent("在历史中的位置", value: "第 \(rank) 百分位")
                            .accessibilityIdentifier("phonePulseRank")
                    }
                    if !result.pauseComparison && estimate.comparisonDays > 0 {
                        LabeledContent("参考日期", value: "\(estimate.referenceGroup) · \(estimate.comparisonDays) 天")
                    }
                    if !result.pauseComparison, let threshold = estimate.highThreshold {
                        LabeledContent("偏高界限", value: threshold.formatted(.number.precision(.fractionLength(0...1))) + " 次/分")
                    }
                    if hrv != nil || result.state != .missingHRV { Text(result.reason) }
                    Text(result.contextDetails)
                    Divider()
                    Text(LivePressure.cadenceText)
                    Text(LivePressure.method)
                    Text(PulseEstimate.rangeMethod)
                    Text(PulseEstimate.confirmation)
                    Text(PulseEstimate.thresholdMethod)
                    Text(PressureAssessment.method)
                    Text("压力参考只反映静止心率相对平时的变化。实测 HRV 和睡眠用于解释变化和判断是否提醒，不改变数字。心率分位只表示在个人历史中的位置。")
                }
                .padding(.top, 10).foregroundStyle(PhoneStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.subheadline).lineSpacing(4)
            }
            .font(.subheadline.weight(.semibold)).tint(PhoneStyle.accent)
        }
        .phoneCard(padding: 16)
    }

    private func factor(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(PhoneStyle.muted).fixedSize()
                Spacer(minLength: 0)
                Text(value).foregroundStyle(PhoneStyle.ink).fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(PhoneStyle.muted)
                Text(value).foregroundStyle(PhoneStyle.ink)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
