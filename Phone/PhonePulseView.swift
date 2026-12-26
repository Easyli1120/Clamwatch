import SwiftUI

struct PhonePulseView: View {
    let samples: [TimedValue]
    let hrv: [TimedValue]
    @ObservedObject var sleep: PhoneSleepSync
    @State private var expanded = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Date.now
            let assessment = PressureAssessment(sedentary: samples, hrv: hrv,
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
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Text(live.basis).fixedSize()
                    Spacer(minLength: 4)
                    Text("前台每 6 分钟复查").font(.footnote).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(live.basis)
                    Text("前台每 6 分钟复查").font(.footnote)
                }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneStyle.mint)
            HStack(spacing: 12) {
                Image(systemName: live.symbol)
                    .font(.title3.weight(.medium)).foregroundStyle(PhoneStyle.mint)
                    .frame(width: 39, height: 39)
                    .background(PhoneStyle.mint.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                Text(live.title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phonePressureStatus")
            }
            Text(live.explanation(result)).font(.subheadline).lineSpacing(3)
            Divider().overlay(.white.opacity(0.2))
            if let bpm = estimate.recentBPM {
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
                if let time = estimate.measuredAt {
                    Text("静止心率 · \(time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))) 测量 · 近 6 分钟 \(estimate.sampleCount) 条")
                        .font(.footnote).foregroundStyle(.white.opacity(0.83))
                }
            } else if let date = estimate.measurementText {
                Text("上次静止心率测于 " + date).font(.footnote)
            }
            Text(PressureAssessment.limitation).font(.footnote).foregroundStyle(.white.opacity(0.83))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(PhoneStyle.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func pulseReading(_ bpm: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(Int(bpm.rounded()))").font(.system(size: 40, weight: .semibold, design: .rounded))
            Text("次/分").font(.subheadline).foregroundStyle(.white.opacity(0.8))
        }
        .fixedSize()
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
            factor("同期 HRV", result.hrvSummary)
            factor("最近睡眠", result.sleepSummary)
            Divider()
            DisclosureGroup("为什么这样判断？", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 12) {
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
                    Text(result.reason)
                    Text(result.contextDetails)
                    Divider()
                    Text(LivePressure.cadenceText)
                    Text(LivePressure.method)
                    Text(PulseEstimate.rangeMethod)
                    Text(PulseEstimate.confirmation)
                    Text(PulseEstimate.thresholdMethod)
                    Text(PressureAssessment.method)
                    Text("HRV 单独读取，心率分位不代表压力分数。这些信号相互关联，不能确定变化的原因。")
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
