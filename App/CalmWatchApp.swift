import SwiftUI
import UserNotifications
import WatchKit

private final class NotificationDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var openPressure = false

    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              response.notification.request.content.userInfo["route"] as? String == "pressure" else { return }
        await MainActor.run { self.openPressure = true }
    }
}

@main
struct CalmWatchApp: App {
    @WKApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    @StateObject private var sleep: WatchSleepInbox
    @StateObject private var health: WatchHealthStore
    @Environment(\.scenePhase) private var phase

    init() {
        let inbox = WatchSleepInbox()
        _sleep = StateObject(wrappedValue: inbox)
        let store = WatchHealthStore(sleep: inbox)
        store.startObserving()
        _health = StateObject(wrappedValue: store)
    }

    var body: some Scene {
        WindowGroup {
            Dashboard(health: health, sleep: sleep, notifications: notificationDelegate)
                .onChange(of: phase, initial: true) { _, state in
                    health.setForeground(state == .active)
                    if state == .active { sleep.refreshLocal() }
                }
        }
    }
}

enum DialPalette: String, CaseIterable {
    case mint = "深薄荷", tide = "潮绿", dusk = "晚霞", sky = "晴蓝"

    var ink: Color {
        switch self {
        case .mint: Color(red: 0.5255, green: 0.8431, blue: 0.7216)
        case .tide: Color(red: 0.59, green: 0.94, blue: 0.78)
        case .dusk: Color(red: 1, green: 0.73, blue: 0.60)
        case .sky: Color(red: 0.60, green: 0.83, blue: 1)
        }
    }
}

private struct Dashboard: View {
    private enum Page: Hashable { case reading, drinks, sleep }
    private enum Route: Hashable { case reading, sleep, drinks, settings, stress }

    @ObservedObject var health: WatchHealthStore
    @ObservedObject var sleep: WatchSleepInbox
    @ObservedObject var notifications: NotificationDelegate
    @StateObject private var journal = JournalStore.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage("signalKind") private var source = SignalKind.hrv.rawValue
    @AppStorage("dialPalette") private var theme = DialPalette.mint.rawValue
    @AppStorage(dailyGoalKey) private var goal = 0
    @State private var page = Page.reading
    @State private var path: [Route] = []

    private var kind: SignalKind { SignalKind(rawValue: source) ?? .hrv }
    private var accent: Color { (DialPalette(rawValue: theme) ?? .mint).ink }

    var body: some View {
        NavigationStack(path: $path) {
            TabView(selection: $page) {
                readingPage.tag(Page.reading)
                drinksPage.tag(Page.drinks)
                sleepPage.tag(Page.sleep)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .containerBackground(
                LinearGradient(colors: [accent.opacity(0.16), .black], startPoint: .topLeading, endPoint: .bottomTrailing),
                for: .navigation
            )
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: Route.settings) {
                        Image(systemName: "gearshape")
                            .foregroundStyle(accent)
                    }
                    .tint(accent.opacity(0.13))
                    .accessibilityLabel("设置")
                    .accessibilityIdentifier("settings")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .stress: PulsePage(health: health, sleep: sleep).navigationTitle("压力")
                case .reading: ReadingDetail(kind: kind, health: health)
                case .sleep: SleepScoreView(sleep: sleep)
                case .drinks: JournalView(store: journal)
                case .settings: Settings(health: health, source: $source, theme: $theme)
                }
            }
        }
        .tint(accent)
        .onAppear {
            if DialPalette(rawValue: theme) == nil { theme = DialPalette.mint.rawValue }
        }
        .onChange(of: phase, initial: true) { _, state in
            if state == .active {
                journal.reload()
                DrinkBridge.refresh()
                HydrationReminders.shared.sync(journal)
            }
        }
        .task(id: phase == .active && health.canQueryPulse) {
            guard phase == .active && health.canQueryPulse else { return }
            await health.followPressure()
        }
        .onChange(of: goal) { _, _ in DrinkBridge.publish() }
        .onChange(of: notifications.openPressure, initial: true) { _, open in
            guard open else { return }
            page = .reading
            path = [.stress]
            notifications.openPressure = false
        }
        .onOpenURL { url in
            if url.scheme == "calmwatch", url.host == "hrv" {
                source = SignalKind.hrv.rawValue
                path.removeAll()
                page = .reading
            } else if url.scheme == "calmwatch", url.host == "pressure" {
                page = .reading
                path = [.stress]
            }
        }
    }

    private var readingPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                pressureLink
                if kind == .hrv && health.hrvStatus == .needsAuthorization {
                    HRVReadAction(health: health)
                } else {
                    measurementLink
                }
            }
            .padding(.horizontal, 6)
        }
    }

    private var measurementLink: some View {
        let reading = SignalAnalysis(samples: health.data.samples(for: kind), kind: kind).latest
        let empty = health.emptyReadingLabel(for: kind)
        return NavigationLink(value: Route.reading) {
            HStack(spacing: 4) {
                Text(kind == .hrv ? "HRV" : kind.label).font(.footnote.weight(.medium))
                Spacer(minLength: 1)
                if let reading {
                    Text(reading.measuredValue).font(.headline.monospacedDigit()).foregroundStyle(.tint)
                    if kind == .hrv {
                        Text(reading.shortDate)
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                } else {
                    Text(empty).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.68)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(accent.opacity(0.13), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.readingTitle)
        .accessibilityHint("打开测量详情、历史和手动刷新")
        .accessibilityValue(reading?.spokenSummary ?? empty)
        .accessibilityIdentifier("reading")
    }

    private var pressureLink: some View {
        TimelineView(.periodic(from: health.data.quietHeartRate.last?.date ?? .now, by: 60)) { _ in
            let now = Date.now
            let result = health.assessment(now: now)
            let live = LivePressure(assessment: result, now: now)
            let progress = "基线 \(result.pulse.comparisonDays)/\(PulseEstimate.minimumDays) 天"
            let label = live.state == .learning ? "静止心率" : live.referenceTitle
            let subtitle = live.state == .learning ? progress : live.shortTitle
            let age = live.ageText(at: now).map { " · " + $0 } ?? ""
            let fallback = !health.canQueryPulse ? "开启读取" :
                health.metricReadMessages[.quietHeartRate] != nil ? "读取受限" :
                live.state == .noReading && health.isRefreshing ? "正在读取…" : live.shortTitle
            let bpmText = result.pulse.recentBPM?.formatted(.number.precision(.fractionLength(0))) ?? ""
            let spoken = live.referenceValue.map { "\($0)，" + subtitle + age }
                ?? (live.state == .learning ? bpmText + " 次每分，" + progress + age : fallback)
            NavigationLink(value: Route.stress) {
                VStack(spacing: 1) {
                    Text(label).font(.system(.headline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.tint)
                    if let value = live.referenceValue {
                        Text("\(value)")
                            .font(.system(size: 50, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(live.isPrevious ? .secondary : .primary)
                        Text(subtitle + age)
                            .font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                    } else if live.state == .learning, let bpm = result.pulse.recentBPM {
                        MetricNumber(value: bpm.formatted(.number.precision(.fractionLength(0))), unit: "次/分")
                        Text(progress + age).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
                        Text(fallback).font(.title3.weight(.semibold)).padding(.vertical, 5)
                        Text(health.canQueryPulse ? "查看依据" : "轻点选择权限")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, minHeight: 90)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(spoken)
            .accessibilityHint("查看静止心率和综合判断依据")
            .accessibilityIdentifier("showPulse")
        }
    }

    private var sleepPage: some View {
        let records = sleep.snapshot?.records ?? []
        let night = MainSleepSessions.preferredRecord(in: records)
        let score = night.flatMap { SleepScore.evaluate($0).total }
        let date = night?.day.formatted(.dateTime.month().day())
        let duration = night.flatMap { $0.asleepDuration > 0 ? durationText($0.asleepDuration) : nil }
        let empty = !sleep.didRequest ? "设置睡眠读取  ›" : (sleep.isRequesting ? "正在读取睡眠…" : "查看睡眠  ›")
        return ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Label("睡眠", systemImage: "moon.stars.fill")
                    Spacer()
                    if let date { Text(date).foregroundStyle(Color.white.opacity(0.76)) }
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.tint)
                NavigationLink(value: Route.sleep) {
                    VStack(spacing: 9) {
                        if let night {
                            HStack(spacing: 9) {
                                SleepDial(score: score)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 3) {
                                        Text(score == nil ? "查看睡眠" : "睡眠评分")
                                        Image(systemName: "chevron.right").font(.caption2.bold())
                                    }
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.tint)
                                    Text(duration ?? "暂无时长")
                                        .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                                }
                                Spacer(minLength: 0)
                            }
                            Text(sleepInterval(night)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        } else {
                            Text(empty).font(.headline).padding(.vertical, 8)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("睡眠")
                .accessibilityValue([score.map { "\($0) 分" } ?? empty, date, duration].compactMap { $0 }.joined(separator: "，"))
                .accessibilityIdentifier("recovery")
                if night == nil, sleep.didRequest, let status = sleep.status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    private var drinksPage: some View {
        TimelineView(.everyMinute) { clock in
            let total = JournalTotals(journal.combined, on: clock.date).milliliters
            let target = goal > 0 ? "每日目标 \(goal.formatted()) mL" : nil
            let summary = "今日饮用 \(total.formatted()) mL"
            ScrollView {
                VStack(spacing: 5) {
                    if journal.loadError == nil {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Image(systemName: "drop.fill")
                                Text("今日饮水")
                                Spacer(minLength: 2)
                                if goal > 0 && total >= goal { Text("已达标") }
                            }
                            .font(.footnote.weight(.semibold)).foregroundStyle(.tint)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(total.formatted())
                                    .font(.system(.title, design: .rounded, weight: .bold))
                                Text(goal > 0 ? "/ \(goal.formatted()) mL" : "mL")
                                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            }
                            .lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
                            if goal > 0 {
                                WatchProgress(fraction: Double(total) / Double(goal))
                                    .padding(.vertical, 3)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        DrinkAction(store: journal, kind: .water, volume: JournalDrink.defaultMilliliters, quick: true)
                    } else {
                        Button("重新读取饮水记录") {
                            journal.reload()
                            HydrationReminders.shared.sync(journal)
                        }
                    }
                    NavigationLink(value: Route.drinks) {
                        HStack(spacing: 4) {
                            Text("其他饮品")
                            Image(systemName: "chevron.right").font(.caption2.bold())
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, minHeight: 35)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("其他饮品")
                    .accessibilityValue(journal.loadError ?? [summary, target].compactMap { $0 }.joined(separator: "，"))
                    .accessibilityHint("选择饮品和容量")
                    .accessibilityIdentifier("journal")
                }
                .padding(.horizontal, 6)
            }
        }
    }
}

private extension SignalKind {
    var readingTitle: String { self == .hrv ? "最近 HRV · SDNN" : label }
}

private extension SignalReading {
    var measuredValue: String { "\(sample.value.formatted(.number.precision(.fractionLength(0...1)))) \(kind.unit)" }
    var shortDate: String {
        if Calendar.current.isDateInToday(sample.date) {
            return sample.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        }
        return sample.date.formatted(.dateTime.month(.defaultDigits).day())
    }
    var datedMeasurement: String {
        let label = kind == .restingHeartRate ? "记录于" : "测量于"
        return label + sample.date.formatted(date: .abbreviated, time: .shortened)
    }
    var spokenSummary: String {
        [measuredValue, datedMeasurement, band?.label].compactMap { $0 }.joined(separator: "，")
    }
}

private extension WatchHealthStore {
    func emptyReadingLabel(for kind: SignalKind) -> String {
        if kind == .hrv {
            switch hrvStatus {
            case .needsAuthorization: return "需要读取权限"
            case .loading: return "读取中…"
            case .ready, .empty: return "暂无 HRV 记录"
            case .failed: return "暂时无法读取 HRV"
            }
        }
        if isRefreshing { return "正在读取记录…" }
        return didRequestAccess || (kind == .quietHeartRate && requestedPulse) ? "暂无可读记录" : "尚未连接 Apple 健康"
    }
}

private struct HRVReadAction: View {
    @ObservedObject var health: WatchHealthStore

    @ViewBuilder var body: some View {
        switch health.hrvStatus {
        case .needsAuthorization:
            Button("允许读取 HRV") { Task { await health.requestHRVAccess() } }
                .font(.footnote.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("requestHRVAccess")
        case .empty, .failed, .ready:
            ReadingRefresh(health: health, kind: .hrv)
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 36)
        }
    }
}

private struct ReadingDetail: View {
    let kind: SignalKind
    @ObservedObject var health: WatchHealthStore

    var body: some View {
        let analysis = SignalAnalysis(samples: health.data.samples(for: kind), kind: kind)
        let reading = analysis.latest
        List {
            Section(kind == .restingHeartRate ? "最近一条记录" : "最近一次测量") {
                if let reading {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(reading.measuredValue)
                            .font(.system(.title2, design: .rounded, weight: .semibold))
                            .accessibilityIdentifier("readingDetailValue")
                        Text(reading.datedMeasurement)
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("readingDetailTime")
                    }
                    .accessibilityElement(children: .contain)
                    if let baseline = reading.baseline {
                        LabeledContent("全天基线", value: "\(baseline.formatted(.number.precision(.fractionLength(0...1)))) \(kind.unit)")
                    } else {
                        Text("已读到此前 \(reading.baselineDays) 天的记录，满 7 天可比较。").font(.footnote)
                    }
                } else {
                    Text(health.emptyReadingLabel(for: kind))
                        .font(.headline).accessibilityIdentifier("readingState")
                    if kind == .hrv, case .empty = health.hrvStatus {
                        Text("可在 iPhone 的「健康」检查 HRV 记录和知息的读取权限。").font(.footnote)
                    }
                }
                if kind == .hrv {
                    HRVReadAction(health: health)
                    if case let .failed(reason) = health.hrvStatus {
                        Text(reason).font(.footnote).foregroundStyle(.secondary)
                    }
                } else if !health.didRequestAccess && !(kind == .quietHeartRate && health.requestedPulse) {
                    Button("连接健康") { Task { await health.requestAccess() } }
                } else {
                    ReadingRefresh(health: health, kind: kind)
                    if let message = health.metricReadMessages[kind] {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if reading != nil {
                let days = analysis.days(7)
                if kind == .hrv {
                    if health.hrvHistoryReady, let cadence = HRVSamplingInterval(samples: health.data.hrv) {
                        Section("近 7 天采样间隔") {
                            let minutes = Int((cadence.typicalSeconds / 60).rounded())
                            Text(minutes == 0 ? "中位间隔不足 1 分钟" : "中位间隔约 \(minutes) 分钟")
                                .font(.headline).foregroundStyle(.tint)
                                .accessibilityIdentifier("hrvSamplingInterval")
                            Text("来自同一来源的 \(cadence.count) 条自动记录。未佩戴也会拉长间隔，实际采样由系统安排。")
                                .font(.footnote)
                        }
                    }
                    Section("测量时段参考") {
                        if let reference = analysis.hrvReference {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(reference.rangeText).font(.headline.monospacedDigit()).foregroundStyle(.tint)
                                Text("过去 30 天有 \(reference.dayCount) 天可比。这里显示各天中位数的中间 50%。")
                                    .font(.footnote)
                            }
                        } else {
                            Text("至少需要 7 天同来源、同一时段且采样时长相近的 SDNN。").font(.footnote)
                        }
                    }
                    Section("最近测量") {
                        ForEach(Array(health.data.hrv.suffix(5).reversed().enumerated()), id: \.offset) { _, sample in
                            HStack(spacing: 4) {
                                Text(sample.date.formatted(.dateTime.month(.defaultDigits).day().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Text(sample.value.formatted(.number.precision(.fractionLength(0...1))) + " ms")
                                    .foregroundStyle(.tint)
                            }
                            .font(.caption.monospacedDigit())
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Section("近 7 天 · 每日中位数") {
                    ForEach(days.reversed()) { day in
                        HStack {
                            Text(day.date.formatted(.dateTime.month(.defaultDigits).day()))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 2)
                            Text(day.median.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " " + kind.unit } ?? "—")
                                .monospacedDigit()
                        }
                        .font(.footnote)
                    }
                }
            }
            if kind == .hrv {
                Section("读数何时更新") {
                    Text("手表自动采样。打开知息时会读取最新记录，前台有新记录会自动更新。点刷新只会重新读取。")
                        .font(.footnote)
                }
                Section("HRV 是什么") {
                    Text("心率变异性（HRV）描述心跳间隔的波动。这里显示苹果健康记录的 SDNN，单位是毫秒。采样时间由手表决定。")
                        .font(.footnote)
                }
            }
            if #available(watchOS 27, *), kind == .hrv {
                NavigationLink("其他 HRV 指标 · RMSSD") { RMSSDView(health: health) }
                    .font(.footnote)
            }
            if kind != .hrv {
                Text(kind == .quietHeartRate ? "只比较手表标记为静止时的心率。" : "静息心率取自苹果健康的每日估计值。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(kind == .hrv ? "HRV · SDNN" : kind.label)
    }
}

@available(watchOS 27, *)
private struct RMSSDView: View {
    @ObservedObject var health: WatchHealthStore

    var body: some View {
        List {
            Section("最近 30 天") {
                Text("RMSSD 描述相邻心跳间期的变化。这里单独列出苹果健康提供的记录。")
                    .font(.footnote)
                if health.data.rmssd.isEmpty {
                    Text("暂无可读取的 RMSSD 样本。")
                }
                Button(health.didRequestRMSSDAccess ? "检查 RMSSD 授权" : "读取 RMSSD") {
                    Task { await health.requestRMSSDAccess() }
                }
                if let message = health.rmssdMessage { Text(message).font(.footnote) }
            }
            ForEach(Array(health.data.rmssd.reversed().enumerated()), id: \.offset) { _, value in
                VStack(alignment: .leading) {
                    Text("\(value.value.formatted(.number.precision(.fractionLength(1)))) ms")
                    Text(value.date.formatted(.dateTime.month().day().hour().minute(.twoDigits)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("RMSSD")
    }
}

private struct Settings: View {
    @ObservedObject var health: WatchHealthStore
    @Binding var source: String
    @Binding var theme: String
    @AppStorage("alertIntervalMinutes") private var alertInterval = 120
    @AppStorage("pressureIntervalMinutes") private var pressureInterval = 120

    private var pressureStatus: String? {
        if health.notificationPermissionDenied { return "请在系统通知设置中允许「知息」发送通知。" }
        if health.pressureBackgroundUnavailable { return "后台监测未就绪，下次打开时重试。" }
        if !health.pressureAlertsEnabled { return nil }
        if health.needsPressureAccess { return "请在压力页补充健康授权。" }
        if health.data.quietHeartRate.isEmpty || health.data.hrv.isEmpty {
            return "等待读取静止心率和 HRV，请检查健康权限。"
        }
        let result = health.assessment(now: .now)
        if !result.sleep.isComparable { return "等待可比较的睡眠记录，请在睡眠页刷新。" }
        if result.pulse.referenceBPM == nil && result.pulse.recentBPM != nil {
            return "正在积累同时段心率，至少需要 7 天。"
        }
        return nil
    }

    private var pressureSettings: some View {
        Section {
            Toggle("压力偏高提醒", isOn: Binding(
                get: { health.pressureAlertsEnabled },
                set: { enabled in Task { await health.setPressureAlertsEnabled(enabled) } }
            ))
            .accessibilityIdentifier("pressureAlerts")
            .disabled(health.isUpdatingAlertSettings)
            if health.pressureAlertsEnabled {
                Picker("最短提醒间隔", selection: $pressureInterval) {
                    ForEach([15, 30, 60, 120, 240], id: \.self) { minutes in
                        Text("\(minutes) 分钟").tag(minutes)
                    }
                }
                .accessibilityIdentifier("pressureInterval")
            }
            if let status = pressureStatus { Text(status).font(.footnote) }
        } footer: {
            Text("静止心率持续偏高、同期 HRV 偏低且睡眠对照符合条件时提醒。通知显示实测 HRV 和时间。后台提醒可能延迟或错过。")
                .accessibilityIdentifier("pressureAlertExplanation")
        }
    }

    private var lowHRVStatus: String {
        guard let last = health.data.hrv.last else {
            return "暂未读到 HRV。请确认苹果健康中有记录，并已允许知息读取。"
        }
        let value = last.value.formatted(.number.precision(.fractionLength(0...1)))
        let time = last.date.formatted(.dateTime.month().day().hour().minute(.twoDigits))
        return "最近读数 \(value) ms · \(time)"
    }

    var body: some View {
        List {
            Section("饮水") {
                NavigationLink { HydrationReminderView() } label: { Label("喝水提醒", systemImage: "bell.fill") }
                    .accessibilityIdentifier("drinkReminders")
                NavigationLink { HydrationGoalView() } label: { Label("每日喝水目标", systemImage: "drop.fill") }
                    .accessibilityIdentifier("dailyGoal")
            }
            pressureSettings
            Section("显示") {
                Picker("首页指标", selection: $source) {
                    ForEach(SignalKind.allCases, id: \.rawValue) { kind in
                        Text(kind.label).tag(kind.rawValue)
                    }
                }
                .accessibilityIdentifier("dashboardSignal")
                Picker("主题", selection: $theme) {
                    ForEach(DialPalette.allCases, id: \.rawValue) { palette in
                        Text(palette.rawValue).tag(palette.rawValue)
                    }
                }
            }
            Section {
                Toggle("低 HRV 提醒", isOn: Binding(
                    get: { health.lowHRVAlertsEnabled },
                    set: { enabled in Task { await health.setLowHRVAlertsEnabled(enabled) } }
                ))
                .accessibilityIdentifier("lowHRVAlerts")
                .disabled(health.isUpdatingAlertSettings)
                if health.notificationPermissionDenied {
                    Text("系统通知已关闭。请在通知设置中允许「知息」发送提醒。")
                        .font(.footnote)
                }
                if health.lowHRVAlertsEnabled && health.lowHRVBackgroundUnavailable {
                    Text("目前只能在知息打开时监测。下次打开会重试后台监测。")
                        .font(.footnote)
                }
                if health.lowHRVAlertsEnabled { Text(lowHRVStatus).font(.footnote) }
            } footer: {
                Text("任何首页模式下，HRV 低于基线的 80% 时提醒一次。恢复后可再次提醒。基线需要近 30 天中至少 7 天的记录。")
            }
            Section("首页 HRV 提醒") {
                Toggle("读数偏离提醒", isOn: Binding(
                    get: { health.alertsEnabled },
                    set: { enabled in Task { await health.setAlertsEnabled(enabled) } }
                ))
                .accessibilityIdentifier("trendAlerts")
                .disabled(health.isUpdatingAlertSettings)
                if health.alertsEnabled {
                    Picker("最短提醒间隔", selection: $alertInterval) {
                        ForEach([15, 30, 60, 120, 240], id: \.self) { minutes in
                            Text("\(minutes) 分钟").tag(minutes)
                        }
                    }
                }
                Text(health.lowHRVAlertsEnabled
                     ? "低 HRV 已单独提醒。"
                     : "仅在首页显示 HRV 且读数偏低时提醒。压力偏高提醒独立运行。")
                    .font(.footnote)
            }
            Section("Apple 健康") {
                Button("管理读取授权") { Task { await health.requestAccess() } }
                Button(health.isRefreshing ? "刷新中…" : "刷新健康记录") { Task { await health.refresh() } }
                    .disabled(health.isRefreshing)
                if let message = health.message { Text(message).font(.footnote) }
                Text("可在系统健康权限设置中调整授权。刷新会读取已采集的样本，采样时间由手表决定。")
                    .font(.footnote)
            }
        }
        .navigationTitle("设置")
    }
}
