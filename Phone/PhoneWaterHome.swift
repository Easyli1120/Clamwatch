import SwiftUI

struct PhoneWaterHome: View {
    @StateObject private var journal: JournalStore
    @State private var offset = 0
    @State private var recent: UUID?
    @State private var choosing = false
    @State private var drink = DrinkKind.tea
    @State private var volume = JournalDrink.defaultMilliliters

    init() {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewRecords.enabled {
            let cups: [JournalEntry] = (0..<7).flatMap { day in
                let base = Calendar.current.date(byAdding: .day, value: -day, to: Date.now)!
                return (0..<(day == 0 ? 4 : 3 + day % 4)).map { index in
                    let kind: DrinkKind = index == 1 ? .tea : .water
                    let cup = JournalDrink(kind: kind, name: kind.title, milliliters: index == 1 ? 350 : 250, caffeineMilligrams: nil)
                    return JournalEntry(date: base.addingTimeInterval(-Double(300 + index * 3200)), item: .drink(cup))
                }
            }
            _journal = StateObject(wrappedValue: JournalStore(demo: cups))
            return
        }
        #endif
        _journal = StateObject(wrappedValue: JournalStore.shared)
    }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            let calendar = Calendar.current
            let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: clock.date) }
            let selected = days[offset]
            let entries = journal.combined.filter { $0.drink != nil }
            let rows = entries.filter { calendar.isDate($0.date, inSameDayAs: selected) }
            let goal = journal.companion?.goal ?? 0
            let total = JournalTotals(entries, on: clock.date).milliliters
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("饮水记录").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        .frame(minHeight: 44)
                    if let issue = journal.loadError {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(issue)
                            Button("重新读取") { journal.reload(); DrinkBridge.refresh() }
                        }.phoneCard()
                    } else {
                        summary(total: total, goal: goal)
                        if let issue = journal.saveError {
                            Text(issue).font(.footnote).foregroundStyle(PhoneStyle.muted)
                        }
                        week(days, entries: entries)
                        detail(rows, on: selected)
                        Label(journal.syncIssue ?? (journal.companion == nil
                              ? "显示本机记录，等待 Apple Watch 同步。"
                              : "合并显示手机和手表的记录。喝水提醒由手表安排，同步可能有延迟。"),
                              systemImage: "applewatch")
                            .font(.footnote).foregroundStyle(PhoneStyle.muted)
                    }
                }.phonePage()
            }
            .background(PhoneStyle.background.ignoresSafeArea())
            .refreshable { DrinkBridge.refresh() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $choosing) { selection }
        .task(id: recent) {
            guard recent != nil else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            recent = nil
        }
        .sensoryFeedback(.success, trigger: recent) { _, new in new != nil }
    }

    private func summary(total: Int, goal: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("今日饮水", systemImage: "drop.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneStyle.mint)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(total.formatted()).font(.system(size: 48, weight: .semibold, design: .rounded))
                Text(goal > 0 ? "/ \(goal.formatted()) mL" : "mL").font(.headline).foregroundStyle(.white.opacity(0.8))
            }
            .monospacedDigit().minimumScaleFactor(0.68).lineLimit(1)
            .accessibilityElement(children: .combine).accessibilityIdentifier("phoneWaterTotal")
            if goal > 0 {
                ProgressView(value: min(1, Double(total) / Double(goal))).tint(PhoneStyle.mint)
                    .accessibilityLabel("今日进度")
            }
            let canUndo = recent != nil && journal.entries.first?.id == recent
            Button {
                if canUndo, let id = recent {
                    if journal.undoDrink(id) { recent = nil }
                } else {
                    save(.water, amount: JournalDrink.defaultMilliliters)
                }
            } label: {
                Label(canUndo ? "已记录 · 撤销" : "\(JournalDrink.defaultMilliliters) mL 水", systemImage: canUndo ? "arrow.uturn.backward" : "plus")
                    .font(.headline).foregroundStyle(PhoneStyle.evergreen)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(PhoneStyle.buttonGradient, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(canUndo ? "phoneUndoDrink" : "phoneQuickWater")
            Button { choosing = true } label: {
                HStack(spacing: 5) {
                    Text("其他饮品")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneStyle.mint)
            .padding(.vertical, -8).accessibilityIdentifier("phoneChooseDrink")
        }
        .foregroundStyle(.white)
        .padding(22)
        .background(PhoneStyle.heroGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func week(_ days: [Date], entries: [JournalEntry]) -> some View {
        let amounts = days.map { JournalTotals(entries, on: $0).milliliters }
        let peak = CGFloat(max(1, amounts.max() ?? 0))
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("近 7 天").font(.headline)
                Spacer()
                Text("轻点查看明细").font(.footnote).foregroundStyle(PhoneStyle.muted)
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days.indices.reversed(), id: \.self) { index in
                    let current = index == offset
                    Button { offset = index } label: {
                        VStack(spacing: 9) {
                            Capsule().fill(current ? PhoneStyle.accent : PhoneStyle.chartSecondary)
                                .frame(width: 17, height: max(3, 70 * CGFloat(amounts[index]) / peak))
                            Text(index == 0 ? "今天" : days[index].formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_CN"))))
                                .font(.caption.weight(current ? .bold : .regular))
                                .foregroundStyle(current ? PhoneStyle.accent : PhoneStyle.muted)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .bottom)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(days[index].formatted(.dateTime.month().day()))
                    .accessibilityValue("\(amounts[index]) 毫升")
                    .accessibilityAddTraits(current ? .isSelected : [])
                    .accessibilityIdentifier("phoneDrinkDay\(index)")
                }
            }
        }.phoneCard()
    }

    private func detail(_ rows: [JournalEntry], on date: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(offset == 0 ? "今日明细" : date.formatted(.dateTime.month().day())).font(.headline)
                Spacer()
                Text("\(rows.count) 杯 · \(JournalTotals(rows, on: date).milliliters.formatted()) mL")
                    .font(.subheadline).foregroundStyle(PhoneStyle.muted)
            }
            if rows.isEmpty {
                Text(offset == 0 ? "今天还没有记录。点上方按钮记下第一杯。" : "这一天暂无饮水记录。")
                    .font(.subheadline).foregroundStyle(PhoneStyle.muted)
            }
            ForEach(rows, id: \.id) { row in
                if let cup = row.drink {
                    Divider()
                    HStack(spacing: 12) {
                        Image(systemName: cup.kind.symbol).foregroundStyle(PhoneStyle.accent)
                            .frame(width: 38, height: 38).background(PhoneStyle.accent.opacity(0.10), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cup.name).font(.body.weight(.medium))
                            Text(row.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                                .font(.caption.monospacedDigit()).foregroundStyle(PhoneStyle.muted)
                        }
                        Spacer()
                        Text("\(cup.milliliters) mL").font(.headline.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }.phoneCard()
    }

    private var selection: some View {
        NavigationStack {
            Form {
                Picker("饮品", selection: $drink) {
                    ForEach(DrinkKind.allCases, id: \.self) { kind in
                        Label(kind.title, systemImage: kind.symbol).tag(kind)
                    }
                }.pickerStyle(.inline)
                Section("饮用量") {
                    HStack {
                        ForEach(JournalDrink.volumePresets, id: \.self) { amount in
                            Button { volume = amount } label: {
                                Text("\(amount)").font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(PhoneStyle.accent.opacity(volume == amount ? 0.16 : 0), in: Capsule())
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(amount) 毫升")
                            .accessibilityAddTraits(volume == amount ? .isSelected : [])
                        }
                    }
                    Stepper("\(volume) mL", value: $volume, in: 10...3000, step: 10)
                }
            }
            .navigationTitle("其他饮品").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { choosing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("记录") { save(drink, amount: volume); choosing = false }
                        .accessibilityIdentifier("phoneSaveDrink")
                }
            }
        }
    }

    private func save(_ kind: DrinkKind, amount: Int) {
        let cup = JournalDrink(kind: kind, name: kind.title, milliliters: amount, caffeineMilligrams: nil)
        let entry = JournalEntry(date: .now, item: .drink(cup))
        if journal.save(entry) { offset = 0; recent = entry.id }
    }
}
