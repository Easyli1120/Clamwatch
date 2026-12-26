import SwiftUI

struct SleepHome: View {
    @ObservedObject var sync: PhoneSleepSync
    @State private var selectedDay: Date?
    @State private var showingSync = false
    @State private var choosingDay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var nights: [MainSleepSession] { sync.latest?.records ?? [] }
    private var night: MainSleepSession? {
        nights.first { $0.day == selectedDay } ?? MainSleepSessions.preferredRecord(in: nights)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("睡眠").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { showingSync = true } label: {
                        Label("同步", systemImage: "applewatch")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PhoneStyle.accent)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(PhoneStyle.surface, in: Capsule())
                    }
                    .accessibilityLabel("手表同步与睡眠权限")
                    .accessibilityIdentifier("phoneWatchSettings")
                }
                if let night {
                    dateSelector(night)
                    if let message = sync.readMessage {
                        Label(message, systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(PhoneStyle.muted)
                    }
                    NightSummary(night: night)
                        .contentShape(Rectangle())
                        .simultaneousGesture(DragGesture(minimumDistance: 22).onEnded { gesture in
                            let delta = gesture.translation
                            guard abs(delta.width) > max(45, abs(delta.height) * 1.5),
                                  let index = nights.firstIndex(where: { $0.day == night.day }) else { return }
                            let next = index + (delta.width > 0 ? 1 : -1)
                            if nights.indices.contains(next) { select(nights[next]) }
                        })
                        .sensoryFeedback(.selection, trigger: night.day)
                    SleepStagesCard(night: night).id(night.day)
                    if let latest = sync.latest {
                        Text("来自 \(night.sourceName) · 读取于 \(latest.generatedAt.formatted(.dateTime.month().day().hour().minute(.twoDigits)))")
                            .font(.footnote).foregroundStyle(PhoneStyle.muted)
                    }
                } else if sync.didRequest && sync.latest == nil && sync.readMessage == nil {
                    ProgressView("正在读取睡眠…").frame(minHeight: 260)
                } else {
                    SleepWelcome(sync: sync)
                }
                NavigationLink { ScoreBasis() } label: {
                    HStack {
                        Image(systemName: "info.circle").foregroundStyle(PhoneStyle.accent)
                        Text("评分依据")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                    }
                    .phoneCard(padding: 18)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phoneScoreBasis")
            }
            .phonePage()
        }
        .background(PhoneStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { if sync.didRequest { _ = await sync.refresh() } }
        .sheet(isPresented: $showingSync) { WatchSyncSheet(sync: sync) }
        .sheet(isPresented: $choosingDay) { dateList }
        .onChange(of: nights.map(\.day)) { _, days in
            if let selectedDay, !days.contains(selectedDay) { self.selectedDay = nil }
        }
    }

    private func dateSelector(_ night: MainSleepSession) -> some View {
        let index = nights.firstIndex { $0.day == night.day } ?? 0
        return HStack {
            dayButton(index + 1, label: "上一晚", symbol: "chevron.left")
            Spacer()
            Button { choosingDay = true } label: {
                HStack(spacing: 6) {
                    Text(night.day.formatted(.dateTime.month().day().weekday(.abbreviated).locale(Locale(identifier: "zh_CN"))))
                        .font(.headline).lineLimit(1).minimumScaleFactor(0.72)
                    Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(PhoneStyle.muted)
                }
                .frame(minHeight: 44)
            }
            .accessibilityHint("选择醒来日期")
            .accessibilityIdentifier("phoneSleepDate")
            Spacer()
            dayButton(index - 1, label: "下一晚", symbol: "chevron.right")
        }
        .buttonStyle(.plain)
        .padding(.vertical, -7)
    }

    private func dayButton(_ index: Int, label: String, symbol: String) -> some View {
        let valid = nights.indices.contains(index)
        return Button {
            guard nights.indices.contains(index) else { return }
            select(nights[index])
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .foregroundStyle(PhoneStyle.accent.opacity(valid ? 1 : 0.27))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!valid)
        .accessibilityLabel(label)
    }

    private func select(_ record: MainSleepSession) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            selectedDay = record.day == MainSleepSessions.preferredRecord(in: nights)?.day ? nil : record.day
        }
        choosingDay = false
    }

    private var dateList: some View {
        NavigationStack {
            List(nights) { record in
                Button { select(record) } label: {
                    HStack {
                        Text(record.day.formatted(.dateTime.month().day().weekday(.wide)))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(sleepDuration(record.asleepDuration)).foregroundStyle(PhoneStyle.ink)
                            if let total = SleepScore.evaluate(record).total {
                                Text("\(total) 分").font(.caption.weight(.semibold)).foregroundStyle(PhoneStyle.accent)
                            }
                        }
                        if record.day == night?.day {
                            Image(systemName: "checkmark").foregroundStyle(PhoneStyle.accent)
                                .accessibilityLabel("已选")
                        }
                    }
                    .frame(minHeight: 34).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("选择醒来日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { choosingDay = false } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct NightSummary: View {
    let night: MainSleepSession

    var body: some View {
        let score = SleepScore.evaluate(night)
        VStack(spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    ring(score.total)
                    timeSummary.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                }
                VStack(spacing: 16) { ring(score.total); timeSummary }
                    .frame(maxWidth: .infinity)
            }
            if let reason = score.unavailableReason {
                Text(reason.phoneExplanation).font(.footnote).foregroundStyle(Color.white.opacity(0.78))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
            NavigationLink {
                ScoreDetails(night: night, score: score)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.fill").foregroundStyle(PhoneStyle.mint)
                    Text("六项评分").font(.subheadline.weight(.medium))
                    Spacer()
                    if score.availableCount < 6 {
                        Text("\(score.availableCount)/6 项").font(.subheadline).foregroundStyle(Color.white.opacity(0.78))
                    }
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(PhoneStyle.mint)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phoneSleepDetails")
            .padding(.vertical, -10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .foregroundStyle(.white)
        .background {
            ZStack {
                PhoneStyle.heroGradient
                RadialGradient(colors: [PhoneStyle.mint.opacity(0.08), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 165)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func ring(_ total: Int?) -> some View {
        ZStack {
            Circle().stroke(.white.opacity(0.14), lineWidth: 10)
            if let total {
                Circle()
                    .trim(from: 0, to: CGFloat(total) / 100)
                    .stroke(AngularGradient(colors: PhoneStyle.ringColors,
                                            center: .center, startAngle: .zero, endAngle: .degrees(360 * Double(total) / 100)),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(total.map(String.init) ?? "—")
                    .font(.system(size: 43, weight: .semibold, design: .rounded))
                Text(total == nil ? "暂无总分" : "睡眠评分").lineLimit(1).minimumScaleFactor(0.7).font(.caption.weight(.medium)).foregroundStyle(Color.white.opacity(0.78))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .frame(width: 102, height: 102).padding(6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("睡眠评分")
        .accessibilityValue(total.map { "\($0) 分" } ?? "暂无总分")
        .accessibilityIdentifier("phoneSleepScore")
    }

    private var timeSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(night.ambiguousSleepWakeDuration > 0.001 ? "已确认睡眠" : "实际睡眠", systemImage: "bed.double.fill")
                .font(.subheadline.weight(.medium)).foregroundStyle(PhoneStyle.mint)
            let minutes = Int((night.asleepDuration / 60).rounded())
            if minutes >= 60 {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(minutes / 60)").font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    Text("小时")
                    Text("\(minutes % 60)").font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    Text("分")
                }
                .font(.subheadline.weight(.medium))
                .accessibilityElement(children: .combine)
            } else {
                Text(night.asleepDuration > 0 ? sleepDuration(night.asleepDuration) : "暂无时长").font(.title2.bold())
            }
            Text("\(sleepTime(night.start)) – \(sleepTime(night.end))")
            .font(.footnote.monospacedDigit()).foregroundStyle(Color.white.opacity(0.78))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("入睡 \(sleepTime(night.start))，醒来 \(sleepTime(night.end))")
        }
    }
}

private struct SleepWelcome: View {
    @ObservedObject var sync: PhoneSleepSync
    @State private var retrying = false

    var body: some View {
        VStack(spacing: 0) {
            SleepIllustration()
            VStack(spacing: 14) {
                Text(sync.didRequest ? "暂无可读的睡眠记录" : "看看昨晚睡得怎么样")
                    .font(.title2.bold())
                Text(sync.readMessage ?? "允许知息读取「健康」中的睡眠记录，查看每晚的睡眠评分和分期。")
                    .font(.body).foregroundStyle(PhoneStyle.muted).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    retrying = true
                    Task {
                        if sync.didRequest { _ = await sync.refresh() }
                        else { await sync.requestAccess() }
                        retrying = false
                    }
                } label: {
                    Group {
                        if retrying || sync.requesting { ProgressView().tint(PhoneStyle.buttonText) }
                        else { Text(sync.didRequest ? "重新读取" : "允许读取睡眠").font(.headline) }
                    }
                    .foregroundStyle(PhoneStyle.buttonText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .disabled(retrying || sync.requesting)
                .padding(.top, 8)
                .accessibilityIdentifier(sync.didRequest ? "phoneRetrySleep" : "phoneSleepAccess")
                if sync.didRequest {
                    Button("检查睡眠读取权限") { Task { await sync.requestAccess() } }
                        .disabled(sync.requesting || retrying)
                        .accessibilityIdentifier("phoneSleepAccess")
                }
            }
            .multilineTextAlignment(.center)
            .padding(24)
        }
        .background(PhoneStyle.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

private struct SleepIllustration: View {
    var body: some View {
        ZStack {
            PhoneStyle.heroGradient
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 70, weight: .medium))
                .foregroundStyle(.white)
                .shadow(color: PhoneStyle.accent.opacity(0.22), radius: 18, y: 6)
                .offset(y: -16)
            Canvas { context, size in
                let w = size.width, h = size.height
                for (x, y) in [(0.15, 0.30), (0.28, 0.17), (0.68, 0.42), (0.84, 0.24), (0.32, 0.49)] {
                    context.draw(Image(systemName: "sparkle"), at: CGPoint(x: w * x, y: h * y))
                }
                for (level, color) in [PhoneStyle.mint.opacity(0.18), PhoneStyle.mint.opacity(0.22), PhoneStyle.surface].enumerated() {
                    let offset = CGFloat(level) * 0.10
                    var hill = Path()
                    hill.move(to: CGPoint(x: 0, y: h))
                    hill.addLine(to: CGPoint(x: 0, y: h * (0.58 + offset)))
                    hill.addCurve(to: CGPoint(x: w, y: h * (0.55 + offset)),
                                  control1: CGPoint(x: w * 0.4, y: h * (level == 1 ? 0.32 : 0.95)),
                                  control2: CGPoint(x: w * 0.65, y: h * (level == 1 ? 1.25 : 0.52)))
                    hill.addLine(to: CGPoint(x: w, y: h))
                    hill.closeSubpath()
                    context.fill(hill, with: .color(color))
                }
            }
            .foregroundStyle(.white.opacity(0.8)).font(.caption2)
        }
        .frame(height: 185)
        .accessibilityHidden(true)
    }
}

func sleepTime(_ date: Date) -> String {
    date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "zh_CN")))
}

func sleepDuration(_ seconds: TimeInterval) -> String {
    if seconds > 0 && seconds < 60 { return "不足 1 分钟" }
    let minutes = Int((seconds / 60).rounded())
    if minutes < 60 { return "\(minutes) 分钟" }
    return minutes % 60 == 0 ? "\(minutes / 60) 小时" : "\(minutes / 60) 小时 \(minutes % 60) 分"
}
