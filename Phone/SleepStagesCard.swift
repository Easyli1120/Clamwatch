import SwiftUI

private extension SleepRecordStage {
    static let lanes: [Self] = [.awake, .rem, .core, .deep]

    var title: String {
        switch self {
        case .awake: "清醒"
        case .rem: "快速眼动"
        case .core: "核心睡眠"
        case .deep: "深度睡眠"
        case .unspecified: "未分期"
        }
    }

    var color: Color {
        switch self {
        case .awake: PhoneStyle.adaptive(light: 0x74877E, dark: 0x8DA59A)
        case .rem: PhoneStyle.adaptive(light: 0x438E74, dark: 0xAFEDD3)
        case .core: PhoneStyle.adaptive(light: 0x286D57, dark: 0x72C8A7)
        case .deep: PhoneStyle.adaptive(light: 0x123E30, dark: 0x408E73)
        case .unspecified: PhoneStyle.muted
        }
    }
}

struct SleepStagesCard: View {
    let night: MainSleepSession
    @State private var selected: MainSleepSession.StageSpan?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let hasTimeline = night.stageSpans.contains(where: { $0.stage.isStagedSleep })
        VStack(alignment: .leading, spacing: 16) {
            let heading = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            heading {
                Text("睡眠分期").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if !typeSize.isAccessibilitySize { Spacer() }
                if let selected {
                    Button { self.selected = nil } label: {
                        HStack(spacing: 5) {
                            Circle().fill(selected.stage.color).frame(width: 8, height: 8)
                            Text("\(selected.stage.title) \(sleepTime(selected.start))–\(sleepTime(selected.end))")
                                .font(.footnote.monospacedDigit())
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("取消选择")
                    .accessibilityIdentifier("phoneSelectedStage")
                } else if hasTimeline {
                    Text("轻点或滑动查看").font(.footnote).foregroundStyle(PhoneStyle.muted)
                }
            }
            .frame(minHeight: 44)
            .padding(.vertical, -10)
            if hasTimeline {
                SleepTimeline(night: night, selected: $selected)
                if let selected {
                    LabeledContent("本段时长", value: sleepDuration(selected.end.timeIntervalSince(selected.start)))
                        .font(.subheadline.weight(.medium)).foregroundStyle(PhoneStyle.accent)
                }
                if night.unobservedDuration > 0.001 || night.ambiguousStageDuration > 0.001 ||
                    night.ambiguousSleepWakeDuration > 0.001 || night.asleepDuration - night.stagedDuration > 0.001 {
                    Text("空白处缺少明确的分期记录。").font(.footnote).foregroundStyle(PhoneStyle.muted)
                }
                Divider()
            } else {
                Text("这次睡眠没有可显示的分期时段。").font(.subheadline).foregroundStyle(PhoneStyle.muted)
            }
            let columns = Array(repeating: GridItem(.flexible(), alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(SleepRecordStage.lanes, id: \.self) { stage in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle().fill(stage.color).frame(width: 9, height: 9)
                            Text(stage.title).font(.subheadline).foregroundStyle(PhoneStyle.muted)
                        }
                        Text(night.stageDurations[stage].map(sleepDuration) ?? "—")
                            .font(.system(.headline, design: .rounded))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .phoneCard()
        .onChange(of: night.stageSpans) { _, spans in
            if let selected, !spans.contains(selected) { self.selected = nil }
        }
    }
}

private struct SleepTimeline: View {
    let night: MainSleepSession
    @Binding var selected: MainSleepSession.StageSpan?
    private let stages = SleepRecordStage.lanes
    private var start: Date { min(night.start, night.stageSpans.first?.start ?? night.start) }
    private var end: Date { max(night.end, night.stageSpans.last?.end ?? night.end) }
    private var duration: TimeInterval { max(1, end.timeIntervalSince(start)) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(stages, id: \.self) { stage in
                    Text(stage.title).frame(maxHeight: .infinity)
                }
            }
            .font(.caption).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(PhoneStyle.muted).frame(height: 148)
            VStack(spacing: 8) {
                GeometryReader { proxy in
                    Canvas { context, size in draw(in: &context, size: size) }
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            let tapped = span(at: point.x, width: proxy.size.width)
                            selected = tapped == selected ? nil : tapped
                        }
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { drag in
                            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                            selected = span(at: drag.location.x, width: proxy.size.width)
                        })
                }
                .frame(height: 148)
                HStack {
                    Text(sleepTime(start))
                    Spacer()
                    Text(sleepTime(start.addingTimeInterval(duration / 2)))
                    Spacer()
                    Text(sleepTime(end))
                }
                .font(.caption.monospacedDigit()).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .foregroundStyle(PhoneStyle.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("睡眠分期时间轴")
        .accessibilityValue(selected.map { "\($0.stage.title)，\(sleepTime($0.start)) 到 \(sleepTime($0.end))" } ?? "共 \(night.stageSpans.count) 段")
        .accessibilityAdjustableAction { direction in
            let index = selected.flatMap { night.stageSpans.firstIndex(of: $0) }
            let next = direction == .increment ? (index ?? -1) + 1 : (index ?? night.stageSpans.count) - 1
            if night.stageSpans.indices.contains(next) { selected = night.stageSpans[next] }
        }
        .accessibilityIdentifier("phoneSleepTimeline")
    }

    private func span(at x: CGFloat, width: CGFloat) -> MainSleepSession.StageSpan? {
        guard width > 0 else { return nil }
        let fraction = min(1, max(0, x / width))
        let date = start.addingTimeInterval(duration * fraction)
        return night.stageSpans.first { $0.start <= date && (date < $0.end || (date == end && $0.end == end)) }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let laneHeight = size.height / CGFloat(stages.count)
        func x(_ date: Date) -> CGFloat { size.width * date.timeIntervalSince(start) / duration }
        func y(_ stage: SleepRecordStage) -> CGFloat {
            (CGFloat(stages.firstIndex(of: stage) ?? 0) + 0.5) * laneHeight
        }
        for lane in stages.indices {
            let track = CGRect(x: 0, y: CGFloat(lane) * laneHeight + 2, width: size.width, height: laneHeight - 4)
            context.fill(Path(roundedRect: track, cornerRadius: 6), with: .color(PhoneStyle.background.opacity(0.76)))
        }
        for (previous, next) in zip(night.stageSpans, night.stageSpans.dropFirst()) where previous.end == next.start {
            var connector = Path()
            connector.move(to: CGPoint(x: x(previous.end), y: y(previous.stage)))
            connector.addLine(to: CGPoint(x: x(next.start), y: y(next.stage)))
            context.stroke(connector, with: .color(next.stage.color.opacity(0.27)), lineWidth: 2)
        }
        for span in night.stageSpans {
            let width = max(2, x(span.end) - x(span.start))
            let rect = CGRect(x: min(x(span.start), size.width - width), y: y(span.stage) - 11, width: width, height: 22)
            let shape = Path(roundedRect: rect, cornerRadius: min(5, width / 2))
            let opacity = selected == nil || selected == span ? 1.0 : 0.34
            context.fill(shape, with: .color(span.stage.color.opacity(opacity)))
        }
    }
}
