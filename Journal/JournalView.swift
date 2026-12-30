#if os(watchOS)
import SwiftUI
import WatchKit

let dailyGoalKey = "journal.dailyDrinkGoalML"

struct JournalView: View {
    @ObservedObject var store: JournalStore
    @AppStorage(dailyGoalKey) private var goal = 0
    @State private var kind: DrinkKind = .tea
    @State private var volume = JournalDrink.defaultMilliliters
    @State private var choosingVolume = false

    var body: some View {
        TimelineView(.everyMinute) { clock in
            ScrollView {
                VStack(spacing: 6) {
                    Picker("饮品", selection: $kind) {
                        ForEach([DrinkKind.coffee, .tea, .milk, .water, .other], id: \.self) { choice in
                            Label(choice.title, systemImage: choice.symbol)
                                .font(.headline).tag(choice)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.wheel)
                    .frame(height: 73)
                    .accessibilityLabel("饮品")
                    .accessibilityIdentifier("drinkKind")
                    HStack(spacing: 5) {
                        Button { choosingVolume = true } label: {
                            HStack(spacing: 3) {
                                Text("\(String(volume)) mL").monospacedDigit()
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                            .font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 39)
                            .background(.white.opacity(0.14), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("摄入量 \(volume) 毫升")
                        .accessibilityIdentifier("drinkVolume")
                        DrinkAction(store: store, kind: kind, volume: volume)
                    }
                    if let message = store.saveError { Text(message).font(.footnote) }
                    let total = JournalTotals(store.combined, on: clock.date).milliliters
                    if store.loadError == nil {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("今日饮用").font(.footnote).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(String(total)) mL").font(.headline.monospacedDigit())
                            }
                            if goal > 0 {
                                WatchProgress(fraction: Double(total) / Double(goal))
                                Text(total >= goal ? "已达标 · \(goal.formatted()) mL" : "距目标还差 \((goal - total).formatted()) mL")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("今日饮用")
                        .accessibilityValue(Text(goal > 0 ? "\(String(total)) mL，每日目标 \(String(goal)) mL" : "\(String(total)) mL"))
                        .accessibilityIdentifier("drinkToday")
                    }
                    if let message = store.loadError {
                        Text(message).font(.footnote)
                        Button("重新读取") { store.reload(); HydrationReminders.shared.sync(store) }
                    }
                    if let issue = store.syncIssue { Text(issue).font(.footnote).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 3)
            }
        }
        .navigationTitle("饮水")
        .sheet(isPresented: $choosingVolume) {
            NavigationStack {
                VolumeChoices(isGoal: false, selected: volume) { value in
                    volume = value
                    choosingVolume = false
                }
            }
        }
    }

}

struct DrinkAction: View {
    @ObservedObject var store: JournalStore
    let kind: DrinkKind
    let volume: Int
    var quick = false
    @State private var recent: JournalEntry?

    var body: some View {
        let canUndo = recent != nil && store.entries.first?.id == recent?.id
        VStack(spacing: 4) {
            Button {
                if canUndo, let entry = recent {
                    if store.undoDrink(entry.id) {
                        HydrationReminders.shared.sync(store)
                        recent = nil
                        WKInterfaceDevice.current().play(.click)
                    }
                } else {
                    let drink = JournalDrink(kind: kind, name: kind.title, milliliters: volume, caffeineMilligrams: nil)
                    let entry = JournalEntry(date: .now, item: .drink(drink))
                    if store.save(entry) {
                        HydrationReminders.shared.sync(store, ask: true)
                        recent = entry
                        WKInterfaceDevice.current().play(.success)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: canUndo ? "arrow.uturn.backward" : "plus")
                    Text(canUndo ? (quick ? "已记录 · 撤销" : "撤销") : quick ? "\(volume) mL 水" : "记录")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 39)
                .background { MintRibbon() }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(store.loadError != nil)
            .accessibilityLabel(canUndo ? "已记录，撤销" : "记录 \(volume) 毫升\(kind.title)")
            .accessibilityIdentifier(canUndo ? "undoDrink" : quick ? "quickWater" : "saveJournalEntry")
            if quick, let message = store.saveError { Text(message).font(.footnote) }
        }
        .task(id: recent?.id) {
            guard recent != nil else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            recent = nil
        }
        .onChange(of: kind) { recent = nil }
        .onChange(of: volume) { recent = nil }
    }
}

struct HydrationGoalView: View {
    @AppStorage(dailyGoalKey) private var goal = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VolumeChoices(isGoal: true, selected: goal) { value in
            goal = value
            dismiss()
        }
    }
}

private struct VolumeChoices: View {
    let isGoal: Bool
    let selected: Int
    let onSelect: (Int) -> Void
    @State private var custom = ""

    private var presets: [Int] { isGoal ? [1000, 1500, 2000, 2500] : JournalDrink.volumePresets }

    var body: some View {
        List {
            if isGoal {
                Button { onSelect(0) } label: { option("未设置", value: 0) }
                    .accessibilityIdentifier("clearDrinkGoal")
            }
            ForEach(presets, id: \.self) { value in
                Button { onSelect(value) } label: { option("\(value) mL", value: value) }
                    .accessibilityIdentifier((isGoal ? "drinkGoal" : "drinkVolume") + String(value))
            }
            Section {
                TextField("输入毫升数", text: $custom)
                    .accessibilityIdentifier(isGoal ? "drinkCustomGoal" : "drinkCustomVolume")
                let value = Int(custom.trimmingCharacters(in: .whitespacesAndNewlines))
                Button("使用此数值") { if let value { onSelect(value) } }
                    .disabled(!(1...10000).contains(value ?? 0))
                    .accessibilityIdentifier(isGoal ? "applyDrinkGoal" : "applyDrinkVolume")
                if !custom.isEmpty && !(1...10000).contains(value ?? 0) {
                    Text("请输入 1 至 10000 的整数。").font(.footnote)
                }
            } header: {
                Text("自定义（mL）")
            } footer: {
                if isGoal { Text("所有饮品均按记录的毫升数计入目标。") }
            }
        }
        .navigationTitle(isGoal ? "每日喝水目标" : "摄入量")
        .onAppear {
            if selected > 0 && !presets.contains(selected) { custom = String(selected) }
        }
    }

    private func option(_ title: String, value: Int) -> some View {
        HStack {
            Text(title).monospacedDigit()
            Spacer()
            if value == selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
    }
}
#endif
