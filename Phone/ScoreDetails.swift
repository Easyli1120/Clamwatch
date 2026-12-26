import SwiftUI

extension SleepScore.UnavailableReason {
    var phoneExplanation: String {
        switch self {
        case .shortSleep: "这段睡眠不足 2 小时，暂时无法计算整晚总分。"
        case .incomplete: "睡眠记录尚不完整。刚醒来时，可在半小时后下拉刷新。"
        case .conflictingStages: "睡着和清醒记录有较长重叠，暂时无法评分。"
        case .missingTime: "这段睡眠有记录缺口，暂时无法计算总分。"
        case .insufficientStages: "睡眠分期不足，可在六项评分中查看已有数据。"
        case .missingBoutData: "缺少夜间中断明细，请下拉刷新睡眠。"
        }
    }
}

struct ScoreDetails: View {
    let night: MainSleepSession
    let score: SleepScore

    var body: some View {
        List {
            Section {
                LabeledContent(night.day.formatted(.dateTime.month().day().weekday(.wide)),
                               value: score.total.map { "\($0) 分" } ?? "暂无总分")
                    .font(.headline)
            } footer: {
                if let reason = score.unavailableReason { Text(reason.phoneExplanation) }
            }
            Section("睡眠量") {
                metric("入睡至醒来", score.duration, value: sleepDuration(night.end.timeIntervalSince(night.start)))
            }
            Section("睡眠稳定性") {
                metric("长中断总时长", score.longInterruptions, value: score.longInterruptions.map { sleepDuration($0.value) })
                metric("睡眠连续性", score.continuity, value: score.continuity.map { "\($0.value.formatted(.number.precision(.fractionLength(1)))) / 5" })
                metric("实际睡眠占比", score.actualSleep)
            }
            Section("睡眠恢复度") {
                metric("快速眼动占比", score.rem)
                metric("深度睡眠占比", score.deep)
            }
            NavigationLink("评分依据") { ScoreBasis() }
        }
        .scrollContentBackground(.hidden)
        .background(PhoneStyle.background)
        .navigationTitle("六项评分")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func metric(_ title: String, _ component: SleepScore.Component?, value: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(component.map { "\($0.points) 分" } ?? "未评分")
                    .foregroundStyle(PhoneStyle.accent).font(.headline)
            }
            if let component {
                ProgressView(value: Double(component.points), total: 100)
            }
            Text(value ?? component?.value.formatted(.percent.precision(.fractionLength(0...1))) ?? "资料不足")
                .font(.subheadline).foregroundStyle(PhoneStyle.muted)
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 5)
    }
}

struct ScoreBasis: View {
    var body: some View {
        List {
            Section {
                Text("知息参考 Polar Sleep Plus Stages 的六项结构，用 iPhone「健康」中的睡眠记录计算。每项按知息自定公式换算为 1–100 分，六项齐全时取平均并四舍五入。")
            }
            Section("睡眠量") {
                Text("从入睡到最终醒来的时长，包含中途清醒。以 8 小时为满分参考。")
            }
            Section("睡眠稳定性") {
                Text("分别看超过 1 分钟的清醒总时长、睡眠连续性和实际睡着的时间占比。连续性用 1–5 表示，较长的连续睡眠段得分较高。")
            }
            Section("睡眠恢复度") {
                Text("快速眼动和深度睡眠均以入睡至醒来的时长为分母。两项各自以 25% 和 17% 为满分参考。")
            }
            Section("参考资料") {
                Link("Polar Ignite 3 中文手册",
                     destination: URL(string: "https://support.polar.com/e_manuals/ignite-3/polar-ignite-3-user-manual-chinese-simplified/sleep-stages.htm")!)
                Link("Polar 分项与占比说明",
                     destination: URL(string: "https://support.polar.com/en/sleep-plus-stages-sleep-tracking")!)
                Link("成人睡眠时长共识（AASM / SRS）",
                     destination: URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC4434546/")!)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PhoneStyle.background)
        .lineSpacing(4)
        .navigationTitle("评分依据")
        .navigationBarTitleDisplayMode(.inline)
    }
}
