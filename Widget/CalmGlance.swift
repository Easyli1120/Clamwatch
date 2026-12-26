import HealthKit
import SwiftUI
import WidgetKit

private struct Glance: TimelineEntry {
    let date: Date
    var milliseconds: Double?
    var measuredAt: Date?
}

private struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> Glance {
        Glance(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (Glance) -> Void) {
        Task { completion(await latest()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Glance>) -> Void) {
        Task {
            let current = await latest()
            var entries = [current]
            if let sample = current.measuredAt {
                entries.append(Glance(date: sample.addingTimeInterval(6 * 3600)))
            }
            completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(1800))))
        }
    }

    private func latest() async -> Glance {
        let now = Date.now
        guard HKHealthStore.isHealthDataAvailable() else { return Glance(date: now) }
        let predicate = HKQuery.predicateForSamples(
            withStart: now.addingTimeInterval(-6 * 3600), end: now, options: [.strictEndDate])
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRateVariabilitySDNN), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await query.result(for: HKHealthStore()).first,
              sample.endDate > now.addingTimeInterval(-6 * 3600) else { return Glance(date: now) }
        let value = sample.quantity.doubleValue(for: .secondUnit(with: .milli))
        guard value.isFinite, value > 0 else { return Glance(date: now) }
        return Glance(date: now, milliseconds: value, measuredAt: sample.endDate)
    }
}

private struct GlanceFace: View {
    @Environment(\.widgetFamily) var family
    let entry: Glance

    var body: some View {
        Group {
            if family == .accessoryCircular {
                VStack(spacing: -1) {
                    Text("HRV").font(.caption2)
                    Text(entry.milliseconds.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
                        .font(.headline.monospacedDigit())
                }
            } else {
                VStack(alignment: .leading) {
                    Text("知息 · HRV").font(.headline)
                    if let at = entry.measuredAt, let value = entry.milliseconds {
                        Text("\(value.formatted(.number.precision(.fractionLength(0)))) ms · \(at.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text("近 6 小时无可读样本").font(.caption)
                    }
                }
            }
        }
        .privacySensitive()
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "calmwatch://hrv"))
    }
}

struct CalmGlance: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CalmHRV", provider: GlanceProvider()) {
            GlanceFace(entry: $0)
        }
        .configurationDisplayName("知息 · 最近 HRV")
        .description("查看最近六小时内的 SDNN 读数，单位为毫秒。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

private struct PressureGlance: TimelineEntry {
    let date: Date
    var title = "等待读数"
    var measuredAt: Date?
}

private struct PressureProvider: TimelineProvider {
    func placeholder(in context: Context) -> PressureGlance {
        PressureGlance(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (PressureGlance) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await latest()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PressureGlance>) -> Void) {
        Task {
            let current = await latest()
            var entries = [current]
            // Expire estimates independently of the system's next refresh.
            if let measuredAt = current.measuredAt {
                entries.append(PressureGlance(date: measuredAt.addingTimeInterval(PulseEstimate.freshness)))
            }
            completion(Timeline(entries: entries, policy: .after(current.date.addingTimeInterval(PressureCadence.interval))))
        }
    }

    private func latest() async -> PressureGlance {
        let now = Date.now
        let empty = PressureGlance(date: now)
        guard HKHealthStore.isHealthDataAvailable() else { return empty }
        let reader = HealthSignalReader()
        guard let heart = try? await reader.quantities(.quietHeartRate, days: 32, now: now),
              let last = heart.last(where: { !$0.isManual }),
              now.timeIntervalSince(last.date) < PulseEstimate.freshness else { return empty }
        let assessment = PressureAssessment(sedentary: heart, hrv: [], nights: [], now: now)
        let live = LivePressure(assessment: assessment, now: now)
        guard let measuredAt = live.measuredAt,
              Date.now.timeIntervalSince(measuredAt) < PulseEstimate.freshness else { return empty }
        return PressureGlance(date: now, title: live.shortTitle, measuredAt: measuredAt)
    }
}

private struct PressureFace: View {
    @Environment(\.widgetFamily) private var family
    let entry: PressureGlance

    var body: some View {
        let time = entry.measuredAt?.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        Group {
            if family == .accessoryCircular {
                VStack(spacing: -1) {
                    Text("压力估计").font(.caption2)
                    Text(entry.title).font(.caption.bold())
                    if let time { Text(time).font(.caption2.monospacedDigit()) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("压力估计，\(entry.title)。仅按静止心率估计。" + (time.map { "心率测于" + $0 } ?? ""))
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("压力估计 · \(entry.title)").font(.headline)
                    if let time { Text("心率测于 \(time)").monospacedDigit() }
                    Text("仅按静止心率估计").font(.caption)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .privacySensitive()
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "calmwatch://pressure"))
    }
}

private struct CalmPressure: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CalmPressure", provider: PressureProvider()) {
            PressureFace(entry: $0)
        }
        .configurationDisplayName("知息 · 压力估计")
        .description("仅按近 15 分钟内的静止心率估计，显示测量时间。刷新由系统安排。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

@main
struct CalmGlanceBundle: WidgetBundle {
    var body: some Widget {
        CalmGlance()
        CalmPressure()
    }
}
