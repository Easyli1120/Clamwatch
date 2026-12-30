import SwiftUI
import Charts
import HealthKit

struct PhonePressureHome: View {
    @State private var revision = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("压力").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    .frame(minHeight: 44)
                PhoneHistoryView(stressMode: true, revision: revision)
                Text("趋势与历史").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    .padding(.top, 6)
                PhoneHistoryView(stressMode: false, revision: revision)
            }
            .phonePage()
        }
        .background(PhoneStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { revision += 1 }
    }
}

private struct PhoneHistoryView: View {
    private let revision: Int
    private enum Content {
        case loading, authorize, data(SignalAnalysis), pulse([TimedValue], [TimedValue]?, Bool), unavailable(String)
    }

    @Environment(\.scenePhase) private var phase
    private let stressMode: Bool
    @State private var kind: SignalKind
    @State private var period = 7
    @State private var displayedKind: SignalKind?
    @State private var content: Content = .loading
    @State private var loadID = UUID()
    @State private var requesting = false
    private let reader = HealthSignalReader()

    init(stressMode: Bool, revision: Int) {
        self.revision = revision
        self.stressMode = stressMode
        _kind = State(initialValue: stressMode ? .quietHeartRate : .hrv)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !stressMode {
                Picker("指标", selection: $kind) {
                    ForEach(SignalKind.allCases, id: \.self) { metric in
                        Text(metric == .hrv ? "HRV" : metric.label).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("historyMetric")
                .disabled(requesting)
            }
            if displayedKind == kind { currentContent }
            else { loading }
        }
        .task(id: phase == .active ? "\(kind.rawValue)-\(revision)" : nil) {
            guard phase == .active else { return }
            if !requesting { await load(kind) }
            // The clock belongs to the visible tab, independent of when HealthKit writes samples.
            if stressMode {
                #if DEBUG && targetEnvironment(simulator)
                if PreviewRecords.enabled { return }
                #endif
                await reader.followPressure(includePulse: true) {
                    guard !requesting, !Task.isCancelled, phase == .active else { return }
                    await load(kind)
                }
                return
            }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                if !requesting { await load(kind) }
            }
        }
    }

    private var loading: some View {
        ProgressView("正在读取健康记录…").frame(maxWidth: .infinity, minHeight: 240)
    }

    @ViewBuilder private var currentContent: some View {
        switch content {
        case .loading:
            loading
        case .authorize:
            VStack(spacing: 16) {
                Label(stressMode ? "了解近期身体变化" : kind == .hrv ? "心率变异性 (HRV)" : kind.label,
                      systemImage: "waveform.path.ecg").font(.headline).foregroundStyle(PhoneStyle.accent)
                Text(stressMode ? "知息将苹果健康标记为静止的心率与平时对照，给出压力参考。实测 HRV 和睡眠记录可帮助解释变化。" : "允许读取「健康」中的\(kind.label)，即可查看近 7 天或 30 天的变化。")
                    .font(.body).foregroundStyle(PhoneStyle.muted).lineSpacing(4)
                Button { Task { await requestAccess() } } label: {
                    Text(requesting ? "正在请求…" : stressMode ? "选择读取权限" : kind == .hrv ? "允许读取 HRV" : kind == .restingHeartRate ? "允许读取静息心率" : "允许读取心率")
                        .font(.headline).foregroundStyle(PhoneStyle.buttonText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .accessibilityIdentifier(stressMode ? "phonePulseAccess" : "phoneHistoryAccess").disabled(requesting)
            }
            .multilineTextAlignment(.center).padding(.vertical, 14).phoneCard()
        case .pulse(let samples, let hrv, let needsAccess):
            PhonePulseView(samples: samples, hrv: hrv, sleep: PhoneSleepSync.shared)
            if needsAccess {
                Button(requesting ? "正在请求…" : "补充健康授权") {
                    Task { await requestAccess() }
                }
                .disabled(requesting)
                .accessibilityHint("选择是否读取 HRV")
            }
        case .data(let analysis):
            HistoryView(analysis: analysis, period: $period).id(analysis.kind)
        case .unavailable(let reason):
            VStack(alignment: .leading, spacing: 12) {
                Text("暂时无法读取记录").font(.headline)
                Text(reason).foregroundStyle(PhoneStyle.muted)
                Button("重新读取") { Task { await load(kind) } }.buttonStyle(.bordered)
            }
            .phoneCard()
        }
    }

    private func load(_ selected: SignalKind) async {
        let request = UUID()
        loadID = request
        if displayedKind != selected {
            displayedKind = selected
            content = .loading
        }
        #if DEBUG && targetEnvironment(simulator)
        if PreviewRecords.enabled {
            let demo = PreviewRecords.signals(selected)
            content = stressMode ? .pulse(demo, PreviewRecords.signals(.hrv), false)
                                 : .data(SignalAnalysis(samples: demo, kind: selected))
            return
        }
        #endif
        guard HKHealthStore.isHealthDataAvailable() else {
            content = .unavailable("这台 iPhone 无法使用苹果健康。")
            return
        }
        do {
            let status = try await reader.store.statusForAuthorizationRequest(toShare: [], read: [HealthSignalReader.quantityType(selected)])
            guard !Task.isCancelled, loadID == request, selected == kind else { return }
            if status == .shouldRequest {
                content = .authorize
                return
            }
            let now = Date.now
            if stressMode {
                async let authorization = reader.needsPressureRequest()
                async let variability = try? reader.quantities(.hrv, days: 32, now: now)
                let samples = try await reader.quantities(selected, days: 32, now: now)
                guard !Task.isCancelled, loadID == request, selected == kind else { return }

                // Keep the completed card during a recheck of the same pulse. Never
                // pair a changed pulse with HRV from the previous read.
                if case let .pulse(previous, _, needsAccess) = content {
                    if previous != samples { content = .pulse(samples, nil, needsAccess) }
                } else {
                    content = .pulse(samples, nil, false)
                }
                let (hrv, needsAccess) = await (variability, authorization)
                guard !Task.isCancelled, loadID == request, selected == kind else { return }
                content = .pulse(samples, hrv ?? [], needsAccess)
            } else {
                let samples = try await reader.quantities(selected, days: 60, now: now)
                guard !Task.isCancelled, loadID == request, selected == kind else { return }
                content = .data(SignalAnalysis(samples: samples, kind: selected, now: now))
            }
        } catch {
            guard !Task.isCancelled, loadID == request, selected == kind else { return }
            content = .unavailable("请解锁 iPhone，并在「健康」确认知息的读取权限后重试。")
        }
    }

    private func requestAccess() async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        let selected = kind
        do {
            let types = stressMode ? HealthSignalReader.pressureReadTypes : Set<HKObjectType>([HealthSignalReader.quantityType(selected)])
            try await reader.store.requestAuthorization(toShare: [], read: types)
            await load(selected)
        } catch {
            content = .unavailable("请在 iPhone 的「健康」检查知息的读取权限。")
        }
    }
}

private struct HistoryView: View {
    let analysis: SignalAnalysis
    @Binding var period: Int
    @State private var selected: Int?

    var body: some View {
        let days = analysis.days(period)
        let report = analysis.report(days: period)
        let unit = analysis.kind.unit
        if let reading = analysis.latest {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(analysis.kind == .hrv ? "最近 HRV · SDNN" : "最近" + analysis.kind.label,
                          systemImage: "waveform.path.ecg")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneStyle.accent)
                    Spacer()
                    if let band = reading.band {
                        Text(band.label).font(.footnote.weight(.semibold))
                            .foregroundStyle(PhoneStyle.accent)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(PhoneStyle.accent.opacity(0.1), in: Capsule())
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(formatted(reading.sample.value))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(unit).font(.subheadline).foregroundStyle(PhoneStyle.muted)
                    Spacer()
                    Text(reading.sample.date.formatted(.dateTime.month().day().hour().minute(.twoDigits)))
                        .font(.footnote).foregroundStyle(PhoneStyle.muted)
                }
                .monospacedDigit()
                if let baseline = reading.baseline {
                    Text("全天基线 \(formatted(baseline)) \(unit) · 此前 30 天中有 \(reading.baselineDays) 天记录")
                        .font(.footnote).foregroundStyle(PhoneStyle.muted)
                } else {
                    Text("基线积累中 · 此前 30 天已有 \(reading.baselineDays) / 7 天记录")
                        .font(.footnote).foregroundStyle(PhoneStyle.muted)
                }
            }
            .phoneCard()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("historyLatest")

            if analysis.kind == .hrv {
                VStack(alignment: .leading, spacing: 8) {
                    Text("测量时段参考").font(.headline)
                    if let reference = analysis.hrvReference {
                        Text(reference.rangeText).font(.system(.title2, design: .rounded, weight: .semibold))
                            .foregroundStyle(PhoneStyle.accent)
                        Text("过去 30 天中有 \(reference.dayCount) 天可比。取相近时段的每日中位数，显示中间 50% 的范围。")
                    } else {
                        Text("至少需要 7 天同来源、同一时段且采样时长相近的 SDNN 记录。")
                    }
                    Text("只比较本次测量前后 2 小时的历史记录。这个范围供回顾使用，低 HRV 提醒仍依据全天基线。")
                        .foregroundStyle(PhoneStyle.muted)
                }
                .font(.footnote).lineSpacing(3).phoneCard()
                .accessibilityIdentifier("historyReference")
            }
        }
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ForEach([7, 30], id: \.self) { count in
                    Button {
                        selected = nil
                        period = count
                    } label: {
                        Text("近 \(count) 天").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(count == period ? PhoneStyle.accent : PhoneStyle.muted)
                            .background(count == period ? PhoneStyle.accent.opacity(0.10) : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(count == period ? .isSelected : [])
                    .accessibilityIdentifier("historyPeriod\(count)")
                }
            }
            if let value = report.median {
                let focus = selected.flatMap { days.indices.contains($0) ? days[$0] : nil }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(focus.map { "\($0.date.formatted(.dateTime.month().day())) · \($0.count) 条读数" } ?? "\(analysis.kind.label) · 本期中位数")
                            .font(.subheadline).foregroundStyle(PhoneStyle.muted)
                        Spacer()
                        if selected != nil {
                            Button("返回汇总") { selected = nil }
                                .font(.subheadline).foregroundStyle(PhoneStyle.accent)
                        } else {
                            Text("轻点或滑动查看").font(.footnote).foregroundStyle(PhoneStyle.muted)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(focus.map { $0.median.map(formatted) ?? "—" } ?? formatted(value))
                            .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                        Text(unit).font(.subheadline).foregroundStyle(PhoneStyle.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(focus == nil ? "historyMedian" : "historySelection")
                }
                DailyPlot(days: days, unit: unit, selected: $selected)
                if let index = selected, days.indices.contains(index) {
                    let day = days[index]
                    if day.count > 0 {
                        NavigationLink { DayReadings(analysis: analysis, day: day) } label: {
                            HStack {
                                Text("查看当天 \(day.count) 条读数")
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold())
                            }
                            .foregroundStyle(PhoneStyle.accent)
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("historySelectedDay")
                    } else {
                        Text("当天暂无可读记录").font(.footnote).foregroundStyle(PhoneStyle.muted)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("近 \(period) 天没有可读的\(analysis.kind.label)记录。").font(.headline)
                    if let previous = report.previousMedian {
                        Text("上期中位数 \(formatted(previous)) \(unit)，共 \(report.previousObservedDays) 天有记录。")
                            .font(.subheadline).foregroundStyle(PhoneStyle.muted)
                    }
                    Text("可在「健康」的个人资料中检查知息的读取权限。")
                        .font(.subheadline).foregroundStyle(PhoneStyle.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("historyEmpty")
            }
        }
        .phoneCard()
        .onChange(of: days.last?.date) { _, _ in selected = nil }

        if report.median != nil {
            VStack(alignment: .leading, spacing: 12) {
                Text("周期对比").font(.title3.bold())
                Text(observation(report, unit: unit)).font(.body.weight(.medium)).foregroundStyle(PhoneStyle.accent)
                LabeledContent("本期记录", value: "\(report.observedDays) 天 · \(report.sampleCount) 条")
                LabeledContent("上期记录", value: "\(report.previousObservedDays) 天")
                if let previous = report.previousMedian {
                    LabeledContent("上期中位数", value: "\(formatted(previous)) \(unit)")
                }
            }
            .font(.subheadline)
            .phoneCard()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("historyObservation")

            NavigationLink {
                List(days.reversed().filter { $0.count > 0 }) { day in
                    NavigationLink {
                        DayReadings(analysis: analysis, day: day)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(day.date.formatted(.dateTime.month().day().weekday(.wide)))
                                Text("\(day.count) 条读数").font(.footnote).foregroundStyle(PhoneStyle.muted)
                            }
                            Spacer()
                            if let value = day.median { Text("\(formatted(value)) \(unit)").font(.headline).monospacedDigit() }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .navigationTitle("每日中位数")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                HStack {
                    Label("逐日记录", systemImage: "calendar").foregroundStyle(PhoneStyle.accent)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                .phoneCard(padding: 18)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("historyDays")
        }
    }

    private func observation(_ report: SignalReport, unit: String) -> String {
        guard report.previousObservedDays > 0 else { return "上期没有读数，暂时无法比较。" }
        guard report.observedDays >= 2, report.previousObservedDays >= 2, let delta = report.delta else {
            return "两期各有至少两天记录后，再比较变化。"
        }
        let rounded = (delta * 10).rounded() / 10
        guard rounded != 0 else { return "与前 \(period) 天基本持平。" }
        return "比前 \(period) 天\(rounded > 0 ? "高" : "低") \(formatted(abs(rounded))) \(unit)。"
    }
}

private struct DayReadings: View {
    let analysis: SignalAnalysis
    let day: SignalDay

    var body: some View {
        List {
            Section(analysis.kind.label + " · " + day.date.formatted(.dateTime.month().day())) {
                let readings = analysis.readings(on: day.date)
                ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                    LabeledContent {
                        Text("\(formatted(reading.sample.value)) \(analysis.kind.unit)")
                            .font(.headline).foregroundStyle(PhoneStyle.accent)
                    } label: {
                        Text(reading.sample.date.formatted(.dateTime.hour().minute(.twoDigits).second(.twoDigits)))
                    }
                    .monospacedDigit()
                }
            }
        }
        .navigationTitle("单日读数")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private func formatted(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...1)))
}

private struct DailyPlot: View {
    let days: [SignalDay]
    let unit: String
    @Binding var selected: Int?

    private struct Point: Identifiable {
        let id: Int
        let value: Double
        let group: Int
    }

    private var points: [Point] {
        var group = 0
        return days.enumerated().compactMap { index, day in
            guard let value = day.median else { group += 1; return nil }
            return Point(id: index, value: value, group: group)
        }
    }

    var body: some View {
        let plotted = points
        let last = max(1, days.count - 1)
        Chart {
            ForEach(plotted) { point in
                LineMark(x: .value("日期", point.id), y: .value(unit, point.value),
                         series: .value("连续记录", point.group))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("日期", point.id), y: .value(unit, point.value))
                    .symbolSize(selected == point.id ? 90 : (days.count == 7 ? 40 : 14))
            }
            if let selected {
                RuleMark(x: .value("选中日期", selected))
                    .foregroundStyle(PhoneStyle.accent.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .foregroundStyle(PhoneStyle.accent)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXScale(domain: 0...last)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { point in
                        guard let frame = proxy.plotFrame else { return }
                        let bounds = geometry[frame]
                        guard bounds.contains(point), bounds.width > 0 else { return }
                        let index = proxy.value(atX: point.x - bounds.minX, as: Int.self)
                        selected = index == selected ? nil : index
                    }
                    .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { gesture in
                        guard abs(gesture.translation.width) > abs(gesture.translation.height),
                              let frame = proxy.plotFrame else { return }
                        let bounds = geometry[frame]
                        let x = min(bounds.width, max(0, gesture.location.x - bounds.minX))
                        if let index = proxy.value(atX: x, as: Int.self), days.indices.contains(index) {
                            selected = index
                        }
                    })
            }
        }
        .chartXAxis {
            AxisMarks(values: [0, last / 3, last * 2 / 3, last]) { value in
                if let index = value.as(Int.self), days.indices.contains(index) {
                    AxisValueLabel(anchor: index == 0 ? .topLeading : index == last ? .topTrailing : .top) {
                        Text(days[index].date.formatted(.dateTime.month(.defaultDigits).day()))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisGridLine(stroke: StrokeStyle(dash: [3, 3]))
                AxisValueLabel()
            }
        }
        .frame(height: 185)
        .accessibilityLabel("每日中位数趋势")
        .accessibilityValue("\(days.count) 天中有 \(plotted.count) 天记录，单位\(unit)")
        .accessibilityIdentifier("historyChart")
    }
}
