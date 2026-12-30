import SwiftUI

struct PulsePage: View {
    @ObservedObject var health: WatchHealthStore
    @ObservedObject var sleep: WatchSleepInbox

    var body: some View {
        TimelineView(.periodic(from: health.data.quietHeartRate.last?.date ?? .now, by: 60)) { _ in
            let now = Date.now
            let assessment = health.assessment(now: now)
            let live = LivePressure(assessment: assessment, now: now)
            let estimate = assessment.pulse
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if health.canQueryPulse {
                        summary(assessment, live: live)
                        if live.referenceValue != nil {
                            Text(LivePressure.scaleText).font(.footnote)
                        }
                        Text(PressureAssessment.limitation)
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("pulseLimitation")
                        if let message = health.metricReadMessages[.quietHeartRate] {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                        context(assessment, live: live)
                        if health.needsPressureAccess {
                            Button(health.requestingPulse ? "授权中…" : "补充健康授权") {
                                Task { await health.requestPulseAccess() }
                            }.disabled(health.requestingPulse)
                            Text("可选择读取心率和实测 HRV。").font(.footnote).foregroundStyle(.secondary)
                        }
                        if estimate.recentBPM != nil && !assessment.pauseComparison { explanation(estimate) }
                        ReadingRefresh(health: health, kind: .quietHeartRate)
                    } else {
                        Text("静止心率").font(.headline).foregroundStyle(.tint)
                        Text("把静止心率、实测 HRV 和睡眠与自己的历史记录比较。\(PressureAssessment.limitation)").font(.footnote)
                        Button(health.requestingPulse ? "授权中…" : "选择读取权限") {
                            Task { await health.requestPulseAccess() }
                        }
                        .disabled(health.requestingPulse)
                        .accessibilityIdentifier("pulseAccess")
                    }
                }
                .padding(.horizontal, 6)
            }
        }
    }

    private func summary(_ assessment: PressureAssessment, live: LivePressure) -> some View {
        let estimate = assessment.pulse
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(live.referenceValue != nil ? live.referenceTitle : live.basis)
                Spacer(minLength: 2)
                if let time = live.timeText, estimate.recentBPM != nil || live.isPrevious {
                    Text("心率 " + time).monospacedDigit()
                }
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            HStack(spacing: 7) {
                if let value = live.referenceValue {
                    Text("\(value)").font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                Text(live.title).font(.system(size: live.hasEstimate ? 26 : 20, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.75).lineLimit(2)
            }
            .foregroundStyle(.tint)
            if let bpm = estimate.recentBPM {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("静止心率").font(.footnote)
                    Spacer(minLength: 2)
                    Text("\(Int(bpm.rounded())) 次/分").font(.headline.monospacedDigit())
                }.lineLimit(1).minimumScaleFactor(0.8)
                if live.hasEstimate, let delta = estimate.differenceText {
                    Text(delta).font(.footnote)
                } else if assessment.pauseComparison {
                    Text("等待新的静止读数").font(.footnote)
                }
            } else if let time = estimate.measurementText {
                Text("上次 " + time).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pulseSummary")
    }

    private func context(_ result: PressureAssessment, live: LivePressure) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text(live.explanation(result)).font(.footnote).accessibilityIdentifier("pulseExplanation")
            if live.hasEstimate, [.steady, .lower, .rising].contains(live.state) {
                Text(result.reason).foregroundStyle(.secondary)
            }
            Text("这次参考了什么").font(.headline).foregroundStyle(.tint)
            Text("HRV  ·  " + result.hrvSummary).accessibilityIdentifier("pulseHRV")
            Text("睡眠  ·  " + result.sleepSummary)
            Text(LivePressure.cadenceText).foregroundStyle(.secondary)
            Text(result.contextDetails).foregroundStyle(.secondary)
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func explanation(_ estimate: PulseEstimate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("怎么比较的？").font(.headline).foregroundStyle(.tint)
            if let bpm = estimate.referenceBPM {
                Text("平时约 \(Int(bpm.rounded())) 次/分，取自 \(estimate.comparisonDays) 天同时段的静止心率。")
                if let range = estimate.typicalRange {
                    Text("中间一半在 \(range)。")
                }
                Text("近 6 分钟 \(estimate.sampleCount) 条，三个时段中有 \(estimate.coveredWindows) 段有记录。")
            }
            Text(LivePressure.method)
            Text(PulseEstimate.confirmation)
            Text("详细计算方法见手机「压力」。").foregroundStyle(.secondary)
        }
        .font(.footnote)
    }
}
