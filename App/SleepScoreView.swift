import SwiftUI

struct SleepScoreView: View {
    @ObservedObject var sleep: WatchSleepInbox
    @Environment(\.scenePhase) private var phase
    @State private var selectedDay: Date?
    @State private var choosingDate = false

    private var nights: [MainSleepSession] { sleep.snapshot?.records ?? [] }
    private let ink = Color.white

    var body: some View {
        let night = nights.first { $0.day == selectedDay } ?? MainSleepSessions.preferredRecord(in: nights)
        Group {
            if nights.count > 1, let night {
                TabView(selection: Binding(get: { night.day }, set: { selectedDay = $0 })) {
                    ForEach(nights) { record in
                        details(for: record).tag(record.day)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .sensoryFeedback(.selection, trigger: night.day)
            } else {
                details(for: night)
            }
        }
        .navigationTitle("睡眠")
        .task(id: phase) {
            if phase == .active { sleep.refresh() }
        }
        .sheet(isPresented: $choosingDate) {
            List {
                ForEach(Array(nights.enumerated()), id: \.element.id) { index, record in
                    Button {
                        selectedDay = record.day
                        choosingDate = false
                    } label: {
                        HStack {
                            Text(record.day.formatted(.dateTime.month().day().weekday()))
                            if record.day == night?.day {
                                Spacer()
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityIdentifier("sleepDate-\(index)")
                }
            }
            .navigationTitle("选择日期")
        }
    }

    private func details(for night: MainSleepSession?) -> some View {
        let score = night.map { SleepScore.evaluate($0) }
        let value = score?.total

        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(nights.count > 1 ? "左右滑动" : "睡眠评分")
                        .accessibilityIdentifier("sleepScoreType")
                    Spacer(minLength: 4)
                    if let night {
                        if nights.count > 1 {
                            Button { choosingDate = true } label: {
                                HStack(spacing: 3) {
                                    Text(night.day.formatted(.dateTime.month().day()))
                                    Image(systemName: "chevron.down").font(.caption2)
                                }
                                .frame(minHeight: 36)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.tint)
                            .accessibilityLabel(night.day.formatted(.dateTime.month().day()))
                            .accessibilityHint("轻点选择日期，或左右滑动切换")
                            .accessibilityIdentifier("sleepDatePicker")
                        } else {
                            Text(night.day.formatted(.dateTime.month().day()))
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)

                if !sleep.didRequest {
                    Button(sleep.authorizing ? "正在授权…" : "允许读取睡眠") {
                        Task { await sleep.requestAccess() }
                    }
                    .disabled(sleep.authorizing)
                    .accessibilityIdentifier("allowWatchSleep")
                    Text("直接读取手表记录，iPhone 可补全历史。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Text(value.map { "\($0) 分" } ?? "暂无总分")
                        .font(.system(value == nil ? .headline : .title, design: .rounded, weight: .semibold))
                        .foregroundStyle(ink)
                    Spacer(minLength: 0)
                    if let night {
                        Text(sleepInterval(night)).font(.caption).foregroundStyle(.tint)
                    }
                }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .monospacedDigit()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("知息睡眠评分")
                    .accessibilityValue(value.map { "\($0) 分" } ?? "暂无总分")
                    .accessibilityIdentifier("sleepScoreValue")

                VStack(spacing: 5) {
                    if let night, night.asleepDuration > 0 {
                        let title = night.ambiguousSleepWakeDuration > 0.001 ? "已确认睡眠" : "实际睡眠"
                        HStack {
                            Text(title)
                            Spacer()
                            Text(durationText(night.asleepDuration)).monospacedDigit()
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(ink)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(title)
                        .accessibilityValue(durationText(night.asleepDuration))
                        .accessibilityIdentifier("sleepDuration")
                    }
                    stageRow("清醒", stage: .awake, id: "awake", night: night)
                    stageRow("快速眼动", stage: .rem, id: "rem", night: night)
                    stageRow("核心睡眠", stage: .core, id: "core", night: night)
                    stageRow("深度睡眠", stage: .deep, id: "deep", night: night)
                }
                if let night, let score {
                    NavigationLink {
                        SleepComponentsView(night: night, score: score)
                    } label: {
                        HStack {
                            Text("六项评分")
                            Spacer()
                            if score.availableCount < 6 {
                                Text("\(score.availableCount)/6 项").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("sleepScoreDetails")
                }
                if let reason = explanation(for: score) {
                    Text(reason).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("sleepScoreReason")
                }
                if let night, let source = sleep.sourceText(for: night) {
                    Text(source)
                        .font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("sleepSource")
                }
                if let status = sleep.status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
                if sleep.didRequest { syncButton }
            }
            .padding(.horizontal, 2)
        }
    }

    private var syncButton: some View {
        Button(sleep.isRequesting ? "正在读取…" : "刷新睡眠") { sleep.refresh(manual: true) }
            .disabled(sleep.isRequesting)
            .accessibilityIdentifier("refreshPhoneSleep")
    }

    private func explanation(for score: SleepScore?) -> String? {
        guard let score else { return nil }
        switch score.unavailableReason {
        case .shortSleep: return "这段睡眠不足 2 小时，无法计算整晚总分。"
        case .incomplete: return "尚未读到完整睡眠。刚醒时，可在半小时后刷新。"
        case .conflictingStages: return "睡着与清醒的记录有较长重叠，无法可靠评分。"
        case .missingTime: return "这段睡眠中途有较长的记录缺口。"
        case .insufficientStages: return "睡眠分期不足，六项评分中可查看已有数据。"
        case .missingBoutData: return "缺少夜间中断明细，请刷新睡眠。"
        case nil: return nil
        }
    }

    private func stageRow(_ title: String, stage: SleepRecordStage, id: String, night: MainSleepSession?) -> some View {
        let value = night?.stageDurations[stage].map(durationText) ?? "—"
        return VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(value).monospacedDigit().foregroundStyle(ink)
            }
            if let night, let seconds = night.stageDurations[stage] {
                WatchProgress(fraction: seconds / max(1, night.end.timeIntervalSince(night.start)))
            }
        }
        .font(.footnote)
        .padding(.vertical, 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value == "—" ? "无可用记录" : value)
        .accessibilityIdentifier("sleepStage-\(id)")
    }
}

private struct SleepComponentsView: View {
    let night: MainSleepSession
    let score: SleepScore

    var body: some View {
        List {
            Section("睡眠量") {
                let clock = Date.FormatStyle(date: .omitted, time: .shortened)
                let nextDay = Calendar.current.isDate(night.start, inSameDayAs: night.end) ? "" : "次日"
                let times = "\(night.start.formatted(clock)) → \(nextDay)\(night.end.formatted(clock))"
                metric("入睡至醒来", id: "duration", value: durationText(night.end.timeIntervalSince(night.start)),
                       score: score.duration, note: times)
            }
            Section("睡眠稳定性") {
                metric("长中断总时长", id: "longInterruptions", value: score.longInterruptions.map { durationText($0.value) },
                       score: score.longInterruptions, note: "累计每次超过1分钟的清醒")
                metric("睡眠连续性", id: "continuity",
                       value: score.continuity.map { "\($0.value.formatted(.number.precision(.fractionLength(1)))) / 5" },
                       score: score.continuity)
                metric("实际睡眠占比", id: "actualSleep", value: percentage(score.actualSleep), score: score.actualSleep)
            }
            Section("睡眠恢复度") {
                metric("快速眼动占比", id: "rem", value: percentage(score.rem), score: score.rem)
                metric("深度睡眠占比", id: "deep", value: percentage(score.deep), score: score.deep)
            }
        }
        .navigationTitle("六项评分")
    }

    private func percentage(_ component: SleepScore.Component?) -> String? {
        component?.value.formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func metric(_ title: String, id: String, value: String?, score: SleepScore.Component?, note: String? = nil) -> some View {
        let observed = value ?? "资料不足"
        let points = score.map { "\($0.points) 分" } ?? "未评分"
        return VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(observed).font(.body.weight(.medium))
                Spacer(minLength: 2)
                Text(points).font(.footnote).foregroundStyle(score == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            }
            .monospacedDigit()
            if let score {
                WatchProgress(fraction: Double(score.points) / 100)
            }
            if let note { Text(note).font(.caption2).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([observed, points, note].compactMap { $0 }.joined(separator: "，"))
        .accessibilityIdentifier("sleepMetric-\(id)")
    }
}

func durationText(_ seconds: TimeInterval) -> String {
    if seconds > 0 && seconds < 60 { return "不足1分钟" }
    let minutes = Int((seconds / 60).rounded())
    if minutes < 60 { return "\(minutes)分钟" }
    let remainder = minutes % 60
    return remainder == 0 ? "\(minutes / 60)小时" : "\(minutes / 60)小时\(remainder)分"
}

func sleepInterval(_ night: MainSleepSession) -> String {
    let format = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    return night.start.formatted(format) + " – " + night.end.formatted(format)
}
